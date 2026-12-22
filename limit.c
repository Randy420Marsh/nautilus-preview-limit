/* Limits how many cached previews (thumbnails) GNOME Files / Nautilus has open at the same time.
 *
 * Nautilus 50 (src/nautilus-image.c) opens the preview file of every picture in view at once, then waits for one of about ten
 * decoding threads. In a big folder hundreds of files stay open, which can end in "Too many open files" and a crash.
 *
 * This library is loaded into Nautilus with LD_PRELOAD. It holds back g_file_read_async() for files in the preview cache: at most
 * NAUTILUS_PREVIEW_LIMIT (default 16) are open, the newest request goes first, and everything else is passed on unchanged.
 *
 * Build: gcc -O2 -Wall -shared -fPIC limit.c -o limit.so $(pkg-config --cflags --libs gio-2.0) -ldl
 *
 * SPDX-License-Identifier: MIT
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <gio/gio.h>
#include <stdlib.h>
#include <string.h>

typedef void (*ReadAsync) (GFile *, int, GCancellable *, GAsyncReadyCallback, gpointer);
typedef GFileInputStream *(*ReadFinish) (GFile *, GAsyncResult *, GError **);

typedef struct
{
    GFile *file;
    int priority;
    GCancellable *cancellable;
    GAsyncReadyCallback callback;
    gpointer data;
} Request;

/* Everything below is only touched on the main thread. */
static ReadAsync real_read_async;
static ReadFinish real_read_finish;
static GQueue waiting = G_QUEUE_INIT;
static GAsyncResult *ours;              /* the result Nautilus is being told about right now */
static gboolean got_stream;
static int open_now, limit = 16;

static void start_next (void);

static gboolean
one_closed (gpointer unused)
{
    open_now--;
    start_next ();
    return G_SOURCE_REMOVE;
}

/* The last user of the file is often a decoding thread: do the counting back on the main thread. */
static void
stream_closed (gpointer unused, GObject *stream)
{
    g_idle_add_full (G_PRIORITY_DEFAULT, one_closed, NULL, NULL);
}

static void
file_opened (GObject *file, GAsyncResult *result, gpointer data)
{
    Request *r = data;

    ours = result;
    got_stream = FALSE;
    r->callback (file, result, r->data);        /* Nautilus calls g_file_read_finish() in here, see below */
    ours = NULL;

    if (!got_stream)                            /* cancelled or failed: nothing is open */
    {
        g_idle_add_full (G_PRIORITY_DEFAULT, one_closed, NULL, NULL);
    }
    g_object_unref (r->file);
    g_clear_object (&r->cancellable);
    g_free (r);
}

static void
start_next (void)
{
    while (open_now < limit)
    {
        Request *r = g_queue_pop_tail (&waiting);       /* the newest request belongs to what is in view now */

        if (r == NULL)
        {
            break;
        }
        open_now++;
        real_read_async (r->file, r->priority, r->cancellable, file_opened, r);
    }
}

static void __attribute__ ((constructor))
setup (void)
{
    const char *wanted = getenv ("NAUTILUS_PREVIEW_LIMIT");

    real_read_async = (ReadAsync) dlsym (RTLD_NEXT, "g_file_read_async");
    real_read_finish = (ReadFinish) dlsym (RTLD_NEXT, "g_file_read_finish");
    if (wanted != NULL && atoi (wanted) > 0)
    {
        limit = atoi (wanted);
    }
    /* Programs started from Nautilus do not need this library. */
    const char *before = getenv ("NAUTILUS_LD_PRELOAD");
    if (before != NULL && *before != '\0')
    {
        setenv ("LD_PRELOAD", before, 1);
    }
    else
    {
        unsetenv ("LD_PRELOAD");
    }
    unsetenv ("NAUTILUS_LD_PRELOAD");
}

void
g_file_read_async (GFile *file, int priority, GCancellable *cancellable, GAsyncReadyCallback callback, gpointer data)
{
    const char *path = g_file_peek_path (file);

    if (path == NULL || strstr (path, "/thumbnails/") == NULL || !g_main_context_is_owner (g_main_context_default ()))
    {
        real_read_async (file, priority, cancellable, callback, data);
        return;
    }

    Request *r = g_new0 (Request, 1);
    r->file = g_object_ref (file);
    r->priority = priority;
    r->cancellable = cancellable != NULL ? g_object_ref (cancellable) : NULL;
    r->callback = callback;
    r->data = data;
    g_queue_push_tail (&waiting, r);
    start_next ();
}

GFileInputStream *
g_file_read_finish (GFile *file, GAsyncResult *result, GError **error)
{
    GFileInputStream *stream = real_read_finish (file, result, error);

    if (result == ours && stream != NULL)
    {
        got_stream = TRUE;
        g_object_weak_ref (G_OBJECT (stream), stream_closed, NULL);
    }
    return stream;
}
