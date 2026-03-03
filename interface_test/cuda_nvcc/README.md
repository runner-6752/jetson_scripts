
### 配置nvcc环境变量
```bash
#打开~/.bashrc
sudo vim ~/.bashrc
#在文本末输入如下代码：
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/cuda/lib64
export PATH=$PATH:/usr/local/cuda/bin
export CUDA_HOME=/usr/local/cuda
#更新环境变量配置
source ~/.bashrc

# 查看cuda版本
nvcc -V
```
---


### 修改日志
- 去掉无用变量：原来的 float *d; cudaMalloc(&d, sz); 没用，已删除
- host 内存用 std::vector：自动释放，不怕漏 free()
- 可配置参数：./a.out 1048576 256 方便在 Jetson 上压测
- 计时：用 CUDA events 给 kernel 计时
- 正确性校验：至少能判断结果是否对（不是只打印前8个）
  
---

### 编译和运行

```bash
nvcc -O2 -std=c++14 test.cu -o test
./test
./test 1048576 256
```
