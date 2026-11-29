#ifndef MICFLOW_LC3_SHIM_H
#define MICFLOW_LC3_SHIM_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct MicFlowLC3Decoder MicFlowLC3Decoder;

/// Create a 48 kHz, 5 ms (240 samples/frame) LC3plus mono decoder.
MicFlowLC3Decoder *micflow_lc3_create(void);

/// Decode one 111-byte LC3plus frame into 240 Float32 PCM samples.
/// Pass frame == NULL or frame_len == 0 to invoke Packet Loss Concealment (PLC).
/// Returns 0 on normal decode, 1 on PLC, -1 on error.
int micflow_lc3_decode_float(MicFlowLC3Decoder *dec,
                             const uint8_t *frame,
                             size_t frame_len,
                             float *out_pcm_240);

void micflow_lc3_destroy(MicFlowLC3Decoder *dec);

#ifdef __cplusplus
}
#endif

#endif
