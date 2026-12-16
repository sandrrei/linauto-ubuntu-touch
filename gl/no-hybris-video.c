/* media-hub's client library opens a session with the Android decoding service
 * when a player is created, also for audio (HybrisVideoSink::createFactory).
 * In the radio's window this blocks for 10 s and crashes. These stubs replace
 * the calls into libhybris' media layer: audio works, video is not shown. */
#include <stddef.h>
#include <stdint.h>
static int session;
void *decoding_service_create_session(uint32_t handle) { (void)handle; return &session; }
void *decoding_service_get_igraphicbufferconsumer(void) { return NULL; }
void *gl_consumer_create_by_id_with_igbc(unsigned int texture, void *consumer) { (void)texture; (void)consumer; return NULL; }
int gl_consumer_set_frame_available_cb(void *w, void *cb, void *context) { (void)w; (void)cb; (void)context; return 0; }
void gl_consumer_get_transformation_matrix(void *w, float *m) { (void)w; for (int i = 0; m && i < 16; i++) m[i] = i % 5 == 0; }
void gl_consumer_update_texture(void *w) { (void)w; }
