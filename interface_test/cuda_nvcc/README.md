# 🔧 What I improved (重点)
	•	✅ 统一错误处理：CUDA_CHECK() + CUDA_KERNEL_CHECK()，出错直接定位到行号
	•	✅ 去掉无用变量：你原来的 float *d; cudaMalloc(&d, sz); 没用，已删除
	•	✅ host 内存用 std::vector：自动释放，不怕漏 free()
	•	✅ 可配置参数：./a.out 1048576 256 方便在 Jetson 上压测
	•	✅ 计时：用 CUDA events 给 kernel 计时
	•	✅ 正确性校验：至少能判断结果是否对（不是只打印前8个）
---

# 🧪 Compile & Run

```bash
nvcc -O2 -std=c++14 test_v2.cu -o test_v2
./test_v2
./test_v2 1048576 256
```
