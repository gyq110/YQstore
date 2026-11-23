# YQstore

YQstore 是用 C 和 SPDK 实现的用户态文件系统原型，核心实现称为 ZVFS。应用通过 `LD_PRELOAD` 加载 `libstore.so` 后，`/zvfs` 下的文件访问由 ZVFS 接管，数据存放在 SPDK Blobstore 中。普通 Linux 路径继续交给 libc。

项目已用 fio、RocksDB、FastDFS 和 MySQL InnoDB 验证应用接入。MySQL 测试覆盖建表、读写、正常关库后重启读回，以及 `mysqlslap` 混合负载。

## 实现

| 模块 | 职责 |
| --- | --- |
| [`src/shim.c`](src/shim.c) | 拦截文件和目录接口，按路径或文件描述符分流，用互斥锁保护进程内共享状态 |
| [`src/zvfs.c`](src/zvfs.c) | 挂载 Blobstore，管理打开文件的偏移和缓冲区，执行读写、扩容及目录操作 |
| [`src/inode.c`](src/inode.c) | 管理 inode、目录树和 fd 映射，将 inode 表序列化到 super blob |

ZVFS 将 SPDK 的异步 I/O 封装为同步文件接口。每次提交后轮询 SPDK 线程，等完成回调再返回。非对齐写入按 I/O 单元执行读改写。FastDFS 调优包括减少 inode 表保存频率、复用打开的 blob，以及缓存不超过 50 KiB 的文件内容。

## 目录结构

```text
YQstore/
├── Makefile
├── src/                 # ZVFS、inode 和接口拦截实现
├── include/             # C 头文件
├── config/              # SPDK NVMe bdev 配置
├── tools/               # Blobstore 重置工具源码
├── benchmarks/fio/      # fio 先写后读任务配置
├── docs/                # 开发笔记、复现命令和原始截图
├── build/               # 编译生成的目标文件和依赖文件
└── bin/                 # libstore.so 和 clear_all_inode
```

## 构建与运行

测试环境为 Ubuntu 22.04 x86-64 虚拟机（8 vCPU），SPDK 提交 `87f0c9d07`。Linux 对照使用同一虚拟机内的 ext4，ZVFS 使用配置中的 SPDK NVMe bdev。

1. 准备已构建的 SPDK 及其 DPDK 依赖，并为测试 NVMe 配置大页和设备访问权限。
2. 在 [`config/zvfs.json`](config/zvfs.json) 中设置测试 NVMe 的 PCI 地址 `traddr`。保留控制器名 `Nvme0`，ZVFS 挂载 `Nvme0n1` 上已有的 Blobstore。
3. 在 YQstore 根目录构建。如果项目位于 SPDK 的 `examples/YQstore` 下，直接执行下面的命令。其他位置可传入 `SPDK_ROOT_DIR=/path/to/spdk`。

```bash
make lib       # bin/libstore.so
make tools     # bin/clear_all_inode，可选
```

默认配置文件路径由构建过程解析为绝对路径。切换配置文件时，先执行 `make clean`，再用 `make lib tools ZVFS_CONFIG=/path/to/zvfs.json` 构建。

测试时使用有权访问 SPDK 设备的账号，为访问 `/zvfs` 的应用设置 `LD_PRELOAD="$PWD/bin/libstore.so"`。`bin/clear_all_inode` 会重新初始化配置指向的 Blobstore，运行会清空该测试盘上的 ZVFS 数据。

## 性能测试

### RocksDB 10.10.1 · 2026-11-23

单线程、20 万条键值、16 B key、100 B value，无压缩。先执行 `fillseq,flush`，写入启用 WAL 并设 `--sync=1`。新进程对同一库执行约 30 秒 `readrandom`，设置 `--cache_size=0 --use_direct_reads=1`。Linux 的 SST 读取使用 `O_DIRECT`，ZVFS 的 SST 读取经 hook 进入 SPDK 路径。

| 指标 | Linux ext4 | ZVFS | ZVFS / Linux |
| --- | ---: | ---: | ---: |
| `fillseq` 吞吐 | 1,138 ops/s | 4,425 ops/s | 3.89× |
| `fillseq` P99 延迟 | 1,787.92 µs | 573.81 µs | 0.32× |
| `readrandom` 吞吐 | 3,822 ops/s | 9,972 ops/s | 2.61× |
| `readrandom` P99 延迟 | 575.34 µs | 247.09 µs | 0.43× |

`fillseq` 行统计的是顺序写阶段，命令随后执行 `flush`。两边的随机读均找到全部被查询的键。原始结果见 [Linux 写入](docs/images/image-29.png)、[ZVFS 写入](docs/images/image-27.png)、[Linux 随机读](docs/images/image-31.png)和 [ZVFS 随机读](docs/images/image-32.png)。

**持久性边界**　当前 ZVFS 的 `fsync` 和 `fdatasync` 对虚拟 fd 直接返回成功。写入吞吐对应两套实现各自的同步行为，断电恢复和与 ext4 等价的持久性仍待验证。

### fio、FastDFS 与 MySQL · 2026-11-19

| 负载 | Linux ext4 | ZVFS | 原始结果 |
| --- | ---: | ---: | --- |
| fio 3.35 顺序写，512 B、`psync`、QD 1、20 秒 | 3,912 IOPS | 约 10,600 IOPS | [Linux](docs/images/image-15.png) · [ZVFS](docs/images/image-14.png) |
| FastDFS 上传 13,112 个文件 | 52 s | 19 s | [Linux](docs/images/image-22.png) · [ZVFS](docs/images/image-20.png) |
| FastDFS 下载，60 秒 | 106,396 次成功 | 110,117 次成功 | [Linux](docs/images/image-22.png) · [ZVFS](docs/images/image-21.png) |
| MySQL 8.0.46 `mysqlslap mixed`，1 客户端、每轮 10,000 条查询、3 轮 | 17.608 s/轮 | 13.073 s/轮 | [Linux](docs/images/image-24.png) · [ZVFS](docs/images/image-23.png) |

fio 表中为当时的顺序写结果。当前 [`zvfs_sync.fio`](benchmarks/fio/zvfs_sync.fio) 使用 `stonewall` 在写入后另起一组执行读取。应用配置和历史输出见 [开发与测试记录](docs/LearnSpdk.md)。

### 复现 RocksDB 对照

在项目根目录执行。`db_bench` 指向 RocksDB 10.10.1 的可执行文件。示例为每侧分配单独的测试目录。

```bash
db_bench=/home/gyq2/src/rocksdb/db_bench

run_rocksdb() {
  local preload="$1" db="$2"

  LD_PRELOAD="$preload" "$db_bench" --db="$db" \
    --benchmarks=fillseq,flush --num=200000 --threads=1 \
    --compression_type=none --histogram=1 --disable_wal=0 --sync=1 &&
  LD_PRELOAD="$preload" "$db_bench" --db="$db" \
    --benchmarks=readrandom --use_existing_db=1 --num=200000 \
    --duration=30 --threads=1 --compression_type=none --histogram=1 \
    --cache_size=0 --use_direct_reads=1 --mmap_read=0
}

run_rocksdb '' "$(mktemp -d /tmp/yqstore-rocksdb.XXXXXX)"
run_rocksdb "$PWD/bin/libstore.so" "/zvfs/rocksdb-bench-$(date +%s)"
```
