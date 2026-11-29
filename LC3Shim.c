#include "LC3Shim.h"
#include <lc3.h>
#include <stdlib.h>
#include <string.h>

#define MICFLOW_LC3_DT_US 5000
#define MICFLOW_LC3_SR_HZ 48000
#define MICFLOW_LC3_FRAME_SAMPLES 240

struct MicFlowLC3Decoder {
    lc3_decoder_t dec;
    void *mem;
};

MicFlowLC3Decoder *micflow_lc3_create(void) {
    unsigned sz = lc3_decoder_size(MICFLOW_LC3_DT_US, MICFLOW_LC3_SR_HZ);
    if (sz == 0) return NULL;
    MicFlowLC3Decoder *wrapper = (MicFlowLC3Decoder *)calloc(1, sizeof(MicFlowLC3Decoder));
    if (!wrapper) return NULL;
    wrapper->mem = calloc(1, sz);
    if (!wrapper->mem) {
        free(wrapper);
        return NULL;
    }
    wrapper->dec = lc3_setup_decoder(MICFLOW_LC3_DT_US, MICFLOW_LC3_SR_HZ, 0, wrapper->mem);
    if (!wrapper->dec) {
        free(wrapper->mem);
        free(wrapper);
        return NULL;
    }
    return wrapper;
}

int micflow_lc3_decode_float(MicFlowLC3Decoder *dec,
                             const uint8_t *frame,
                             size_t frame_len,
                             float *out_pcm_240) {
    if (!dec || !dec->dec || !out_pcm_240) return -1;
    if (!frame || frame_len == 0) {
        return lc3_decode(dec->dec, NULL, 0, LC3_PCM_FORMAT_FLOAT, out_pcm_240, 1);
    }
    return lc3_decode(dec->dec, frame, (int)frame_len, LC3_PCM_FORMAT_FLOAT, out_pcm_240, 1);
}

void micflow_lc3_destroy(MicFlowLC3Decoder *dec) {
    if (!dec) return;
    free(dec->mem);
    free(dec);
}
