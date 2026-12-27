#ifndef LATEXSNIP_ORT_H
#define LATEXSNIP_ORT_H

#include <stddef.h>
#include <stdint.h>

/// The few ONNX Runtime calls the Pix2Text engine needs. The library is opened
/// from a path at run time (it is downloaded with the model), so the app neither
/// links nor ships it. Every call returns 0 on success; on failure `error` holds
/// the reason.

typedef struct LSOrtModel LSOrtModel;

int ls_ort_open(const char *library, const char *encoder, const char *decoder, int threads,
                LSOrtModel **out, char *error, size_t error_size);
void ls_ort_close(LSOrtModel *model);

/// Encodes one 1x3xSxS image and keeps the result for `ls_ort_next`.
int ls_ort_encode(LSOrtModel *model, const float *pixels, int64_t side, char *error, size_t error_size);

/// The most likely token after `tokens`.
int ls_ort_next(LSOrtModel *model, const int64_t *tokens, size_t count, int64_t *next,
                char *error, size_t error_size);

#endif
