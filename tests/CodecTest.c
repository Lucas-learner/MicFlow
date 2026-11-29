#include "LC3Shim.h"
#include <lc3.h>
#include <assert.h>
#include <math.h>
#include <stdlib.h>
#include <stdio.h>

int main(void) {
    void *mem = calloc(1, lc3_encoder_size(5000, 48000));
    lc3_encoder_t encoder = lc3_setup_encoder(5000, 48000, 0, mem);
    MicFlowLC3Decoder *decoder = micflow_lc3_create();
    assert(encoder && decoder);
    float input[240], output[240];
    unsigned char frame[111];
    double energy = 0;
    for (int packet = 0; packet < 60; packet++) {
        for (int i = 0; i < 240; i++)
            input[i] = 0.1f * sinf(2 * 3.14159265f * 440 * (packet * 240 + i) / 48000);
        assert(lc3_encode(encoder, LC3_PCM_FORMAT_FLOAT, input, 1, 111, frame) == 0);
        assert(micflow_lc3_decode_float(decoder, frame, 111, output) == 0);
        for (int i = 0; i < 240; i++) {
            assert(isfinite(output[i]));
            if (packet > 10) energy += output[i] * output[i];
        }
    }
    assert(energy > 1);
    assert(micflow_lc3_decode_float(decoder, NULL, 0, output) >= 0);
    for (int i = 0; i < 240; i++) assert(isfinite(output[i]));
    micflow_lc3_destroy(decoder);
    free(mem);
    puts("PASS: bundled 48 kHz/5 ms codec, non-silent decode, packet-loss concealment");
}
