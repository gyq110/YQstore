# YQstore

为了提升mysql，fastdfs，rocksdb等应用读写磁盘的性能，使用C和spdk实现了一个对下管理文件，操作磁盘，对上提供第三方应用需要的接口的存储组件

## 性能对照

两侧运行在同一虚拟机内。Linux 侧使用 ext4，ZVFS 侧使用 SPDK NVMe bdev。

| 测试 | 参数与指标 | Linux ext4 | ZVFS | ZVFS 相对变化 | 原始输出 |
| --- | --- | ---: | ---: | --- | --- |
| fio 顺序写 | 先写后读的写阶段，512 B、`psync`、QD 1、20 秒，IOPS | 4,092 | 约 11,100 | 约 2.71× | [Linux](docs/images/fio-read-write-ext4.png) · [ZVFS](docs/images/fio-read-write-zvfs.png) |
| fio 顺序读 | 写入完成后顺序读，512 B、`psync`、QD 1、20 秒，IOPS | 4,096 | 约 11,800 | 约 2.88× | [Linux](docs/images/fio-read-write-ext4.png) · [ZVFS](docs/images/fio-read-write-zvfs.png) |
| RocksDB 顺序写 | 20 万条、单线程、WAL 开启、`sync=1`，`fillseq` 吞吐 | 1,138 ops/s | 4,425 ops/s | 3.89× | [Linux](docs/images/image-29.png) · [ZVFS](docs/images/image-27.png) |
| RocksDB 随机读 | 20 万条工作集、单线程、30 秒、关闭 block cache、直接读，吞吐 | 3,822 ops/s | 9,972 ops/s | 2.61× | [Linux](docs/images/image-31.png) · [ZVFS](docs/images/image-32.png) |
| RocksDB 随机读 | 同上，P99 延迟 | 575.34 µs | 247.09 µs | 降低 57.1% | [Linux](docs/images/image-31.png) · [ZVFS](docs/images/image-32.png) |
| FastDFS 上传 | 单客户端进程，13,112 个文件，耗时 | 52 s | 19 s | 减少 63.5% | [Linux](docs/images/image-22.png) · [ZVFS](docs/images/image-20.png) |
| FastDFS 下载 | 随机下载 60 秒，成功次数 | 106,396 | 110,117 | 增加 3.5% | [Linux](docs/images/image-22.png) · [ZVFS](docs/images/image-21.png) |
| MySQL 混合查询 | `mysqlslap`，1 客户端、每轮 10,000 条查询、3 轮，平均耗时 | 17.608 s/轮 | 13.073 s/轮 | 减少 25.8% | [Linux](docs/images/image-24.png) · [ZVFS](docs/images/image-23.png) |


## 项目结构

```text
YQstore/
├── src/                 # POSIX hook、ZVFS 和 inode 实现
├── include/             # C 头文件
├── config/zvfs.json     # SPDK NVMe bdev 配置
├── tools/               # Blobstore 初始化与重置工具源码
├── benchmarks/fio/      # fio 任务配置
├── docs/                # 开发笔记与原始测试截图
├── Makefile
├── build/               # 构建生成的目标文件与依赖文件
└── bin/                 # 构建生成的 libstore.so 和 clear_all_inode
```

## 测试环境

- 虚拟机为 Ubuntu 22.04.1 LTS x86-64，内核 `5.15.0-203-generic`。分配 8 vCPU，CPU 型号为 AMD Ryzen 9 8945HX，可见内存 7.7 GiB。
- 编译器为 GCC 11.4.0。SPDK 使用提交 `87f0c9d07` 和其 DPDK 子模块，分配 1,024 个 2 MiB 大页。
- Linux 数据放在虚拟机内的 ext4。测试机 `/tmp` 开启 `chattr +S`，实测的 RocksDB 目录和 SST 也继承了该属性。复现时对独立的 ext4 测试目录设置 `+S`。
- ZVFS 使用 VMware 虚拟 NVMe 控制器，测试机 PCI 地址为 `0000:03:00.0`，SPDK bdev 为 `Nvme0n1`。实际地址在 [config/zvfs.json](config/zvfs.json) 的 `traddr` 中配置。
- 测试程序为 fio 3.35、RocksDB 10.10.1、FastDFS 6.18.1 和 MySQL 8.0.46。FastDFS 使用 libfastcommon 1.0.88 与 libserverframe 1.2.15。

## 获取源码与依赖

在 Ubuntu 上安装构建工具。SPDK 自身的依赖由 `scripts/pkgdep.sh` 安装。

```bash
sudo apt-get update
sudo apt-get install git build-essential cmake pkg-config bison \
  libaio-dev libgflags-dev libncurses-dev libssl-dev libtirpc-dev
```

首次准备 SPDK 时，检出测试使用的版本，然后初始化 DPDK 等子模块。

```bash
git clone https://github.com/spdk/spdk.git "$HOME/spdk"
cd "$HOME/spdk"
git checkout 87f0c9d07
git submodule update --init --recursive
sudo ./scripts/pkgdep.sh
./configure
make -j"$(nproc)"
```

在 SPDK 的 `examples` 下获取 YQstore。递归克隆用于已登记提交的子模块，已有工作副本可单独运行 `git submodule update`。

```bash
git clone --recurse-submodules http://gitlab.0voice.com/gaoyongqi/YQstore.git \
  "$HOME/spdk/examples/YQstore"
cd "$HOME/spdk/examples/YQstore"
git submodule update --init --recursive
git submodule status --recursive
```

当前仓库的 [`.gitmodules`](.gitmodules) 记录了四个上游地址，测试依赖的提交尚未登记为 Git 子模块。若 `git submodule status` 为空，用以下命令按实测版本拉取源码。FastDFS 的两个构建依赖也放在 `third_party/`。

```bash
mkdir -p third_party
git clone --depth 1 -b fio-3.35 https://github.com/axboe/fio.git third_party/fio
git clone --depth 1 -b v10.10.1 https://github.com/facebook/rocksdb.git third_party/rocksdb
git clone --depth 1 -b V6.18.1 https://github.com/happyfish100/fastdfs.git third_party/fastdfs
git clone --depth 1 -b mysql-8.0.46 https://github.com/mysql/mysql-server.git third_party/mysql
git clone --depth 1 -b V1.0.88 https://github.com/happyfish100/libfastcommon.git third_party/libfastcommon
git clone --depth 1 -b V1.2.15 https://github.com/happyfish100/libserverframe.git third_party/libserverframe
```

## 复现测试
1. 编译动态库指令(YQstore/bin/libstore.so)
```shell
make lib
```
2. 编译清除工具(YQstore/bin/clear_all_inode)
```shell
make tools
```
3. 这里我们测试完一个应用完之后调用
```shell
./bin/clear_all_inode
```
清除这个blobstore里面的所有cluster，因为一次测完我们一个blobstore的空间不够
### fio

对两个测试文件使用同一份参数。当前仓库的 [fio 配置](benchmarks/fio/zvfs_sync.fio)。

```bash
LD_PRELOAD=./bin/libstore.so /home/gyq2/src/fio/fio ./benchmarks/fio/zvfs_sync.fio
```
测试的时候把`home/gyq2/src/fio/fio`改成你fio的位置，测试内核的时候去掉`LD_PRELOAD=./bin/libstore.so `

### RocksDB

使用 16 B key、100 B value，无压缩。每侧先同步填入 20 万条并 flush，再用新进程随机读 30 秒。`--cache_size=0` 关闭 RocksDB block cache，Linux 的直接读通过 `O_DIRECT` 绕过虚拟机页缓存，ZVFS 的文件读经 hook 接入 SPDK。
1. zvfs
- 写
```bash
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
  /home/gyq2/src/rocksdb/db_bench \
  --db=/zvfs/rocksdb \
  --benchmarks=fillseq,flush \
  --num=200000 --threads=1 --compression_type=none \
  --histogram=1 --disable_wal=0 --sync=1
```
- 读
```bash
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
  /home/gyq2/src/rocksdb/db_bench \
  --db=/zvfs/rocksdb \
  --benchmarks=readrandom --use_existing_db=1 \
  --num=200000 --duration=30 --threads=1 --compression_type=none \
  --histogram=1 --cache_size=0 --use_direct_reads=1
```
2. linux
- 写
```bash
  /home/gyq2/src/rocksdb/db_bench \
  --db=/tmp/rocksdb \
  --benchmarks=fillseq,flush \
  --num=200000 --threads=1 --compression_type=none \
  --histogram=1 --disable_wal=0 --sync=1
```
- 读
```bash
  /home/gyq2/src/rocksdb/db_bench \
  --db=/tmp/rocksdb \
  --benchmarks=readrandom --use_existing_db=1 \
  --num=200000 --duration=30 --threads=1 --compression_type=none \
  --histogram=1 --cache_size=0 --use_direct_reads=1
```

### FastDFS
#### 前置配置
```shell
   vi /etc/fdfs/storage.conf 
```
修改`store_path0 = /zvfs/`因为我们的zvfs是使用zvfs作为分流的

#### 测试指令(zvfs)
1. 启动
```shell
mkdir -p /tmp/fastdfs && fdfs_trackerd /etc/fdfs/tracker.conf start &&
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so fdfs_storaged /etc/fdfs/storage.conf start
```
2. 测试upload，写性能
```shell
mkdir -p /tmp/bench && cd /tmp/bench &&
/home/gyq2/src/fastdfs/test/gen_files &&
/home/gyq2/src/fastdfs/test/test_upload 0 /etc/fdfs/client.conf
```
3. 测试download，读性能
```shell
/home/gyq2/src/fastdfs/test/test_download 0 /etc/fdfs/client.conf
```
4. 停止fastdfs
```shell
fdfs_storaged /etc/fdfs/storage.conf stop && fdfs_trackerd /etc/fdfs/tracker.conf stop
```

#### 前置配置
```shell
   vi /etc/fdfs/storage.conf 
```
把存储目录换成/tmp

#### 测试指令(linux)
1. 运行fastdfs
```shell
mkdir -p /tmp/fastdfs && fdfs_trackerd /etc/fdfs/tracker.conf start &&fdfs_storaged /etc/fdfs/storage.conf start
```
其他命令没有走我们的库，所以和上面一样

### MySQL

每侧使用独立数据目录、Unix socket 和同一组 InnoDB 参数。关闭 native AIO、binlog 和缓冲池预热，读写 I/O 线程各设为 1。示例使用本机 socket 和测试账号，启动时关闭网络监听。
#### zvfs的测试

#### 初始化目录的指令
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
/home/gyq2/src/mysql-8.0.46/install/bin/mysqld \
  --no-defaults --initialize-insecure --user=root \
  --basedir=/home/gyq2/src/mysql-8.0.46/install \
  --datadir=/zvfs/mysql-test \
  --innodb-use-native-aio=OFF \
  --innodb-read-io-threads=1 --innodb-write-io-threads=1 \
  --innodb-buffer-pool-load-at-startup=OFF \
  --innodb-buffer-pool-dump-at-shutdown=OFF \
  --skip-log-bin
```

#### 启动mysql的指令
```shell
install -d -m 0700 /run/mysql-zvfs &&
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
/home/gyq2/src/mysql-8.0.46/install/bin/mysqld \
  --no-defaults --user=root \
  --basedir=/home/gyq2/src/mysql-8.0.46/install \
  --datadir=/zvfs/mysql-test \
  --innodb-use-native-aio=OFF \
  --innodb-read-io-threads=1 --innodb-write-io-threads=1 \
  --innodb-buffer-pool-load-at-startup=OFF \
  --innodb-buffer-pool-dump-at-shutdown=OFF \
  --skip-log-bin --skip-networking --mysqlx=0 \
  --socket=/run/mysql-zvfs/mysql.sock \
  --pid-file=/run/mysql-zvfs/mysqld.pid
```
#### 在另一个终端运行bench的指令
```shell
/home/gyq2/src/mysql-8.0.46/install/bin/mysqlslap \
  --no-defaults -uroot --socket=/run/mysql-zvfs/mysql.sock \
  --create-schema=mysqlslap_bench --engine=InnoDB \
  --auto-generate-sql --auto-generate-sql-load-type=mixed \
  --concurrency=1 --iterations=3 --number-of-queries=10000
```
#### 关闭mysql
```shell
/home/gyq2/src/mysql-8.0.46/install/bin/mysqladmin \
  --no-defaults -uroot -S /run/mysql-zvfs/mysql.sock shutdown
```



#### linux的测试

#### 初始化目录的指令
```shell
env -u LD_PRELOAD /home/gyq2/src/mysql-8.0.46/install/bin/mysqld \
  --no-defaults --initialize-insecure --user=root \
  --basedir=/home/gyq2/src/mysql-8.0.46/install \
  --datadir=/tmp/mysql-linux-bench \
  --innodb-use-native-aio=OFF \
  --innodb-read-io-threads=1 --innodb-write-io-threads=1 \
  --innodb-buffer-pool-load-at-startup=OFF \
  --innodb-buffer-pool-dump-at-shutdown=OFF \
  --skip-log-bin
```
#### 启动mysql的指令
```shell
install -d -m 0700 /run/mysql-linux-bench &&
env -u LD_PRELOAD /home/gyq2/src/mysql-8.0.46/install/bin/mysqld \
  --no-defaults --user=root \
  --basedir=/home/gyq2/src/mysql-8.0.46/install \
  --datadir=/tmp/mysql-linux-bench \
  --innodb-use-native-aio=OFF \
  --innodb-read-io-threads=1 --innodb-write-io-threads=1 \
  --innodb-buffer-pool-load-at-startup=OFF \
  --innodb-buffer-pool-dump-at-shutdown=OFF \
  --skip-log-bin --skip-networking --mysqlx=0 \
  --socket=/run/mysql-linux-bench/mysql.sock \
  --pid-file=/run/mysql-linux-bench/mysqld.pid
```
#### 在另个终端运行bench的指令
```shell
/home/gyq2/src/mysql-8.0.46/install/bin/mysqlslap \
  --no-defaults -uroot --socket=/run/mysql-linux-bench/mysql.sock \
  --create-schema=mysqlslap_bench --engine=InnoDB \
  --auto-generate-sql --auto-generate-sql-load-type=mixed \
  --concurrency=1 --iterations=3 --number-of-queries=10000
```

#### 关闭mysql
```shell
/home/gyq2/src/mysql-8.0.46/install/bin/mysqladmin \
  --no-defaults -uroot -S /run/mysql-linux-bench/mysql.sock shutdown
```





更多实现细节、火焰图与原始运行记录见 [LearnSpdk.md](docs/LearnSpdk.md)。
