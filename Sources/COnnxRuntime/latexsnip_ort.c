#include "latexsnip_ort.h"
#include "vendor/onnxruntime_c_api.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

struct LSOrtModel {
    const OrtApi *api;
    OrtEnv *env;
    OrtMemoryInfo *memory;
    OrtSession *encoder;
    OrtSession *decoder;
    OrtValue *hidden;
};

static int fail(const OrtApi *api, OrtStatus *status, char *error, size_t size) {
    if (!status) return 0;
    snprintf(error, size, "%s", api->GetErrorMessage(status));
    api->ReleaseStatus(status);
    return 1;
}

#define TRY(call) if (fail(api, (call), error, error_size)) goto failed

int ls_ort_open(const char *library, const char *encoder, const char *decoder, int threads,
                LSOrtModel **out, char *error, size_t error_size) {
    *out = NULL;
    /* Never closed: the runtime keeps threads and globals that outlive a session. */
    void *handle = dlopen(library, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        snprintf(error, error_size, "%s", dlerror());
        return 1;
    }
    const OrtApiBase *(*base)(void) = (const OrtApiBase *(*)(void))dlsym(handle, "OrtGetApiBase");
    const OrtApi *api = base ? base()->GetApi(ORT_API_VERSION) : NULL;
    if (!api) {
        snprintf(error, error_size, "ONNX Runtime API %d is not available", ORT_API_VERSION);
        return 1;
    }

    LSOrtModel *model = calloc(1, sizeof(LSOrtModel));
    OrtSessionOptions *options = NULL;
    if (!model) {
        snprintf(error, error_size, "out of memory");
        return 1;
    }
    model->api = api;
    TRY(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "LaTeXSnip", &model->env));
    TRY(api->DisableTelemetryEvents(model->env));
    TRY(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &model->memory));
    TRY(api->CreateSessionOptions(&options));
    TRY(api->SetIntraOpNumThreads(options, threads));
    TRY(api->CreateSession(model->env, encoder, options, &model->encoder));
    TRY(api->CreateSession(model->env, decoder, options, &model->decoder));
    api->ReleaseSessionOptions(options);
    *out = model;
    return 0;

failed:
    if (options) api->ReleaseSessionOptions(options);
    ls_ort_close(model);
    return 1;
}

void ls_ort_close(LSOrtModel *model) {
    if (!model) return;
    const OrtApi *api = model->api;
    if (model->hidden) api->ReleaseValue(model->hidden);
    if (model->decoder) api->ReleaseSession(model->decoder);
    if (model->encoder) api->ReleaseSession(model->encoder);
    if (model->memory) api->ReleaseMemoryInfo(model->memory);
    if (model->env) api->ReleaseEnv(model->env);
    free(model);
}

int ls_ort_encode(LSOrtModel *model, const float *pixels, int64_t side, char *error, size_t error_size) {
    const OrtApi *api = model->api;
    const int64_t shape[4] = {1, 3, side, side};
    const char *inputs[1] = {"pixel_values"};
    const char *outputs[1] = {"last_hidden_state"};
    OrtValue *input = NULL;
    if (model->hidden) {
        api->ReleaseValue(model->hidden);
        model->hidden = NULL;
    }
    TRY(api->CreateTensorWithDataAsOrtValue(model->memory, (void *)pixels,
                                            (size_t)(3 * side * side) * sizeof(float), shape, 4,
                                            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input));
    TRY(api->Run(model->encoder, NULL, inputs, (const OrtValue *const *)&input, 1,
                 outputs, 1, &model->hidden));
    api->ReleaseValue(input);
    return 0;

failed:
    if (input) api->ReleaseValue(input);
    return 1;
}

int ls_ort_next(LSOrtModel *model, const int64_t *tokens, size_t count, int64_t *next,
                char *error, size_t error_size) {
    const OrtApi *api = model->api;
    const int64_t shape[2] = {1, (int64_t)count};
    const char *inputs[2] = {"input_ids", "encoder_hidden_states"};
    const char *outputs[1] = {"logits"};
    OrtValue *ids = NULL;
    OrtValue *logits = NULL;
    OrtTensorTypeAndShapeInfo *info = NULL;
    if (!model->hidden) {
        snprintf(error, error_size, "no encoded image");
        return 1;
    }
    TRY(api->CreateTensorWithDataAsOrtValue(model->memory, (void *)tokens, count * sizeof(int64_t),
                                            shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &ids));
    const OrtValue *values[2] = {ids, model->hidden};
    TRY(api->Run(model->decoder, NULL, inputs, values, 2, outputs, 1, &logits));
    size_t total = 0;
    float *data = NULL;
    TRY(api->GetTensorTypeAndShape(logits, &info));
    TRY(api->GetTensorShapeElementCount(info, &total));
    TRY(api->GetTensorMutableData(logits, (void **)&data));
    /* 1 x count x vocabulary: only the last row matters */
    const size_t vocabulary = total / count;
    const float *row = data + total - vocabulary;
    size_t best = 0;
    for (size_t i = 1; i < vocabulary; i++) {
        if (row[i] > row[best]) best = i;
    }
    *next = (int64_t)best;
    api->ReleaseTensorTypeAndShapeInfo(info);
    api->ReleaseValue(logits);
    api->ReleaseValue(ids);
    return 0;

failed:
    if (info) api->ReleaseTensorTypeAndShapeInfo(info);
    if (logits) api->ReleaseValue(logits);
    if (ids) api->ReleaseValue(ids);
    return 1;
}
