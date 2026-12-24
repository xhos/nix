// discord records every sink input separately, and one that is paused never starts, times out after
// 30s and takes the whole share's audio down. hide those until they play, then announce them as new
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <pulse/pulseaudio.h>
#include <stdlib.h>
#include <string.h>

#define REAL(f) ((__typeof__(&f))dlsym(RTLD_NEXT, #f))
#define CONTEXTS 32
#define HIDDEN 256

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static struct capture {
  pa_context *ctx;
  pa_context_subscribe_cb_t cb;
  void *userdata;
  uint32_t hidden[HIDDEN];
  int count;
} captures[CONTEXTS];
static int next;

struct request {
  pa_sink_input_info_cb_t cb;
  void *userdata;
};

static struct capture *find(pa_context *c) {
  for (int i = 0; i < CONTEXTS; i++)
    if (c && captures[i].ctx == c) return &captures[i];
  return NULL;
}

static int is_capture(pa_context *c) {
  pthread_mutex_lock(&lock);
  int found = find(c) != NULL;
  pthread_mutex_unlock(&lock);
  return found;
}

static int unhide(struct capture *s, uint32_t idx) {
  for (int i = 0; i < s->count; i++)
    if (s->hidden[i] == idx) {
      s->hidden[i] = s->hidden[--s->count];
      return 1;
    }
  return 0;
}

static pa_context *track(pa_context *c, const char *name) {
  pthread_mutex_lock(&lock);
  struct capture *s = find(c);
  if (s) s->ctx = NULL;
  if (c && name && !strcmp(name, "discord_capture")) {
    if (!s) s = &captures[next++ % CONTEXTS];
    memset(s, 0, sizeof *s);
    s->ctx = c;
  }
  pthread_mutex_unlock(&lock);
  return c;
}

pa_context *pa_context_new(pa_mainloop_api *api, const char *name) {
  return track(REAL(pa_context_new)(api, name), name);
}

pa_context *pa_context_new_with_proplist(pa_mainloop_api *api, const char *name, const pa_proplist *p) {
  const char *n = name ? name : p ? pa_proplist_gets(p, PA_PROP_APPLICATION_NAME) : NULL;
  return track(REAL(pa_context_new_with_proplist)(api, name, p), n);
}

static void on_info(pa_context *c, const pa_sink_input_info *i, int eol, void *userdata) {
  struct request *r = userdata;
  if (!eol && i) {
    int hide = 0;
    pthread_mutex_lock(&lock);
    struct capture *s = find(c);
    if (s) {
      unhide(s, i->index);
      if (i->corked && s->count < HIDDEN) {
        s->hidden[s->count++] = i->index;
        hide = 1;
      }
    }
    pthread_mutex_unlock(&lock);
    if (hide) return;
  }
  r->cb(c, i, eol, r->userdata);
  if (eol) free(r);
}

static struct request *request(pa_sink_input_info_cb_t cb, void *userdata) {
  struct request *r = malloc(sizeof *r);
  if (!r) abort();
  *r = (struct request){cb, userdata};
  return r;
}

pa_operation *pa_context_get_sink_input_info_list(pa_context *c, pa_sink_input_info_cb_t cb, void *userdata) {
  if (!cb || !is_capture(c)) return REAL(pa_context_get_sink_input_info_list)(c, cb, userdata);
  struct request *r = request(cb, userdata);
  pa_operation *o = REAL(pa_context_get_sink_input_info_list)(c, on_info, r);
  if (!o) free(r);
  return o;
}

pa_operation *pa_context_get_sink_input_info(pa_context *c, uint32_t idx, pa_sink_input_info_cb_t cb, void *userdata) {
  if (!cb || !is_capture(c)) return REAL(pa_context_get_sink_input_info)(c, idx, cb, userdata);
  struct request *r = request(cb, userdata);
  pa_operation *o = REAL(pa_context_get_sink_input_info)(c, idx, on_info, r);
  if (!o) free(r);
  return o;
}

static void on_event(pa_context *c, pa_subscription_event_type_t t, uint32_t idx, void *userdata) {
  pa_context_subscribe_cb_t cb = NULL;
  void *u = NULL;
  pthread_mutex_lock(&lock);
  struct capture *s = find(c);
  if (s) {
    cb = s->cb;
    u = s->userdata;
    if ((t & PA_SUBSCRIPTION_EVENT_FACILITY_MASK) == PA_SUBSCRIPTION_EVENT_SINK_INPUT && unhide(s, idx) &&
        (t & PA_SUBSCRIPTION_EVENT_TYPE_MASK) == PA_SUBSCRIPTION_EVENT_CHANGE)
      t = PA_SUBSCRIPTION_EVENT_SINK_INPUT | PA_SUBSCRIPTION_EVENT_NEW;
  }
  pthread_mutex_unlock(&lock);
  if (cb) cb(c, t, idx, u);
}

void pa_context_set_subscribe_callback(pa_context *c, pa_context_subscribe_cb_t cb, void *userdata) {
  pthread_mutex_lock(&lock);
  struct capture *s = find(c);
  if (s) {
    s->cb = cb;
    s->userdata = userdata;
  }
  pthread_mutex_unlock(&lock);
  REAL(pa_context_set_subscribe_callback)(c, s && cb ? on_event : cb, userdata);
}
