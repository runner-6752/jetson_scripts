// test_v2.cu
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cuda_runtime.h>

// -----------------------------
// Error-check helpers
// -----------------------------
#define CUDA_CHECK(call)                                                      \
    do {                                                                      \
        cudaError_t _e = (call);                                              \
        if (_e != cudaSuccess) {                                              \
            fprintf(stderr, "[CUDA] %s:%d: %s failed: %s\n",                  \
                    __FILE__, __LINE__, #call, cudaGetErrorString(_e));       \
            std::exit(EXIT_FAILURE);                                          \
        }                                                                     \
    } while (0)

#define CUDA_KERNEL_CHECK()                                                   \
    do {                                                                      \
        CUDA_CHECK(cudaGetLastError());                                       \
        CUDA_CHECK(cudaDeviceSynchronize());                                  \
    } while (0)

// -----------------------------
// Kernel
// -----------------------------
__global__ void add_kernel(const float* a, const float* b, float* c, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) c[i] = a[i] + b[i];
}

// -----------------------------
// Optional: print GPU info
// -----------------------------
static void print_device_info(int dev = 0) {
    cudaDeviceProp prop{};
    CUDA_CHECK(cudaGetDeviceProperties(&prop, dev));
    printf("GPU %d: %s\n", dev, prop.name);
    printf("  SMs: %d, CC: %d.%d\n", prop.multiProcessorCount, prop.major, prop.minor);
    printf("  Global Mem: %.2f GB\n", prop.totalGlobalMem / (1024.0 * 1024.0 * 1024.0));
    printf("  Max threads/block: %d\n", prop.maxThreadsPerBlock);
}

// -----------------------------
// Main
// -----------------------------
int main(int argc, char** argv) {
    // Configurable parameters
    int n = 1024;
    int tpb = 256;

    // Simple CLI: ./a.out [n] [tpb]
    if (argc >= 2) n = std::atoi(argv[1]);
    if (argc >= 3) tpb = std::atoi(argv[2]);
    if (n <= 0) n = 1024;
    if (tpb <= 0) tpb = 256;

    CUDA_CHECK(cudaSetDevice(0));
    print_device_info(0);

    size_t sz = static_cast<size_t>(n) * sizeof(float);

    // Host buffers (RAII)
    std::vector<float> h_a(n), h_b(n), h_c(n);

    for (int i = 0; i < n; ++i) {
        h_a[i] = static_cast<float>(i);
        h_b[i] = static_cast<float>(i) * 2.0f;
    }

    // Device buffers
    float *d_a = nullptr, *d_b = nullptr, *d_c = nullptr;

    // Use a cleanup lambda to ensure no leaks on early exit
    auto cleanup = [&]() {
        if (d_a) cudaFree(d_a);
        if (d_b) cudaFree(d_b);
        if (d_c) cudaFree(d_c);
    };

    CUDA_CHECK(cudaMalloc((void**)&d_a, sz));
    CUDA_CHECK(cudaMalloc((void**)&d_b, sz));
    CUDA_CHECK(cudaMalloc((void**)&d_c, sz));

    CUDA_CHECK(cudaMemcpy(d_a, h_a.data(), sz, cudaMemcpyHostToDevice));
    CUDA_CHECK(cudaMemcpy(d_b, h_b.data(), sz, cudaMemcpyHostToDevice));

    int bpg = (n + tpb - 1) / tpb;

    // Timing with CUDA events
    cudaEvent_t start{}, stop{};
    CUDA_CHECK(cudaEventCreate(&start));
    CUDA_CHECK(cudaEventCreate(&stop));

    CUDA_CHECK(cudaEventRecord(start));
    add_kernel<<<bpg, tpb>>>(d_a, d_b, d_c, n);
    CUDA_KERNEL_CHECK();
    CUDA_CHECK(cudaEventRecord(stop));
    CUDA_CHECK(cudaEventSynchronize(stop));

    float ms = 0.0f;
    CUDA_CHECK(cudaEventElapsedTime(&ms, start, stop));
    CUDA_CHECK(cudaEventDestroy(start));
    CUDA_CHECK(cudaEventDestroy(stop));

    CUDA_CHECK(cudaMemcpy(h_c.data(), d_c, sz, cudaMemcpyDeviceToHost));

    // Verify correctness (light check)
    bool ok = true;
    for (int i = 0; i < n; ++i) {
        float expect = h_a[i] + h_b[i];
        if (h_c[i] != expect) {
            fprintf(stderr, "Mismatch at %d: got %f expect %f\n", i, h_c[i], expect);
            ok = false;
            break;
        }
    }

    // Print first 8 results
    int show = (n < 8) ? n : 8;
    for (int i = 0; i < show; ++i) {
        printf("%d: %f + %f = %f\n", i, h_a[i], h_b[i], h_c[i]);
    }

    printf("Kernel launch: n=%d, tpb=%d, bpg=%d, time=%.3f ms, status=%s\n",
           n, tpb, bpg, ms, ok ? "OK" : "FAIL");

    cleanup();
    return ok ? 0 : 2;
}