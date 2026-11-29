# YQstore

YQstore 是用 C 和 SPDK 实现的用户态文件系统原型。应用加载 `libstore.so` 后，ZVFS 通过 `LD_PRELOAD` 拦截文件接口，将 `/zvfs` 下的访问接入 SPDK Blobstore。普通 Linux 路径继续交给 libc。

ZVFS 在用户态管理 inode、目录树和文件描述符映射，通过轮询等待 SPDK I/O 完成。项目已用 fio、RocksDB、FastDFS 和 MySQL InnoDB 验证文件访问路径，其中 MySQL 覆盖正常关库后的重启读回。

## 性能对照

两侧运行在同一虚拟机内。Linux 侧使用 ext4，ZVFS 侧使用独立的 SPDK NVMe bdev。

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

RocksDB 顺序写吞吐取自 `fillseq` 阶段，随后执行 `flush`。随机读两侧均找到全部被查询的键。当前 ZVFS 的 `fsync` 和 `fdatasync` 对虚拟 fd 直接返回成功，写入成绩应结合两侧各自的同步语义解读，断电持久性仍待验证。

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

需要从源码构建测试程序时，在 YQstore 根目录执行相应的命令。

```bash
(cd third_party/fio && ./configure && make -j2)
make -C third_party/rocksdb -j2 db_bench

(
  set -e
  for dep in libfastcommon libserverframe fastdfs; do
    (cd "third_party/$dep" && ./make.sh && sudo ./make.sh install)
  done
  sudo ldconfig
)

cmake -S third_party/mysql -B third_party/mysql/build \
  -DCMAKE_BUILD_TYPE=Release -DWITH_UNIT_TESTS=OFF \
  -DCMAKE_INSTALL_PREFIX="$PWD/third_party/mysql/install" \
  -DDOWNLOAD_BOOST=ON -DWITH_BOOST="$PWD/third_party/mysql/boost"
cmake --build third_party/mysql/build --parallel 2
cmake --install third_party/mysql/build
```

## 构建与配置 YQstore

先核对 `traddr` 与专用测试盘的 PCI 地址，控制器名使用 `Nvme0`。以下命令在 YQstore 根目录执行，SPDK 目录按实际位置设置。`setup.sh` 的 `PCI_ALLOWED` 仅填要交给 SPDK 的测试盘地址。

```bash
SPDK_ROOT=$(realpath ../..)
sudo env HUGEMEM=2048 PCI_ALLOWED=0000:03:00.0 "$SPDK_ROOT/scripts/setup.sh"
make -j2 lib tools SPDK_ROOT_DIR="$SPDK_ROOT"
```

输出为 `bin/libstore.so` 和 `bin/clear_all_inode`。默认使用 `config/zvfs.json` 的绝对路径；换配置文件时先 `make clean`，再在构建命令中传入 `ZVFS_CONFIG=/path/to/zvfs.json`。ZVFS 挂载已有的 Blobstore。只有准备空白专用测试盘或明确要重置测试盘时才运行 `bin/clear_all_inode`，它会清空盘上的原数据。

## 复现测试

以下示例在项目根目录用 Bash 执行。ZVFS 进程需要 SPDK 设备访问权限。实测使用 root 运行涉及 SPDK 的测试以及 MySQL 的本机测试实例。先设置通用变量和工具路径。

```bash
YQSTORE_LIB="$PWD/bin/libstore.so"
FIO_BIN="$PWD/third_party/fio/fio"
DB_BENCH="$PWD/third_party/rocksdb/db_bench"
FASTDFS_SRC="$PWD/third_party/fastdfs"
MYSQL_PREFIX="$PWD/third_party/mysql/install"

LINUX_BENCH_ROOT=$(mktemp -d /tmp/yqstore-bench.XXXXXXXX)
chattr +S "$LINUX_BENCH_ROOT"
RUN_ID=${LINUX_BENCH_ROOT##*.}
```

在实测虚拟机上，已有工具的路径如下。有单独安装位置时对应调整这四个变量。

```bash
FIO_BIN=/home/gyq2/src/fio/fio
DB_BENCH=/home/gyq2/src/rocksdb/db_bench
FASTDFS_SRC=/home/gyq2/src/fastdfs
MYSQL_PREFIX=/home/gyq2/src/mysql-8.0.46/install
```

### fio

对两个测试文件使用同一份参数。`--section=write-test` 只执行表中记录的顺序写阶段。当前仓库的 [fio 配置](benchmarks/fio/zvfs_sync.fio) 还定义了顺序读阶段，运行完整作业时由 `stonewall` 保证先写后读。

```bash
job=benchmarks/fio/zvfs_sync.fio
sed "s|^filename=.*|filename=$LINUX_BENCH_ROOT/fio.dat|" "$job" > "$LINUX_BENCH_ROOT/fio-linux.fio"
sed "s|^filename=.*|filename=/zvfs/fio-$RUN_ID.dat|" "$job" > "$LINUX_BENCH_ROOT/fio-zvfs.fio"

LD_PRELOAD= "$FIO_BIN" --section=write-test "$LINUX_BENCH_ROOT/fio-linux.fio"
LD_PRELOAD="$YQSTORE_LIB" "$FIO_BIN" --section=write-test "$LINUX_BENCH_ROOT/fio-zvfs.fio"
```

### RocksDB

使用 16 B key、100 B value，无压缩。每侧先同步填入 20 万条并 flush，再用新进程随机读 30 秒。`--cache_size=0` 关闭 RocksDB block cache，Linux 的直接读通过 `O_DIRECT` 绕过虚拟机页缓存，ZVFS 的文件读经 hook 接入 SPDK。

```bash
run_rocksdb() {
  local preload="$1" db="$2"

  LD_PRELOAD="$preload" "$DB_BENCH" --db="$db" \
    --benchmarks=fillseq,flush --num=200000 --threads=1 \
    --key_size=16 --value_size=100 --compression_type=none \
    --histogram=1 --disable_wal=0 --sync=1 &&
  LD_PRELOAD="$preload" "$DB_BENCH" --db="$db" \
    --benchmarks=readrandom --use_existing_db=1 --num=200000 \
    --duration=30 --threads=1 --key_size=16 --value_size=100 \
    --compression_type=none --histogram=1 \
    --cache_size=0 --use_direct_reads=1 --mmap_read=0
}

run_rocksdb '' "$LINUX_BENCH_ROOT/rocksdb"
run_rocksdb "$YQSTORE_LIB" "/zvfs/rocksdb-$RUN_ID"
```

### FastDFS

实测用单个 tracker、单个 storage，以及启用 `DEBUG` 的测试客户端。若从上游重新编译，先把 `test/test_upload.c` 中 `#ifdef DEBUG` 下 `5K`、`50K`、`200K`、`1M`、`10M`、`100M` 对应的 `/ PROCESS_COUNT` 分子改成 `100000`、`20000`、`10000`、`1000`、`100`、`20`。每次运行进程编号 `0`，对应 13,112 个文件。将 `test/test_download.c` 中 `DEBUG` 下的 `TOTAL_SECONDS` 改成 `60`，再执行 `make -C "$FASTDFS_SRC/test"`。实测虚拟机的客户端已经按这组参数编译。

两侧分别运行以下流程，每次先选择 `backend=linux` 或 `backend=zvfs`。将 `tracker_ip` 设为测试机可达的 IPv4 地址。tracker 使用 `22122`，storage 使用 `23000`。每轮使用单独的 tracker、storage 运行目录和客户端结果目录。

```bash
backend=linux
tracker_ip=192.168.163.140
fdfs_run=$(mktemp -d /tmp/yqstore-fastdfs.XXXXXXXX)
mkdir -p "$fdfs_run"/{conf,tracker,storage,client,work}
fdfs_conf="$fdfs_run/conf"
cp "$FASTDFS_SRC"/conf/*.conf "$fdfs_conf/"

case "$backend" in
  linux) fdfs_preload=''; store_path="$LINUX_BENCH_ROOT/fastdfs"; mkdir -p "$store_path" ;;
  zvfs)  fdfs_preload="$YQSTORE_LIB"; store_path=/zvfs ;;
esac

printf 'tracker_server = %s:22122\n' "$tracker_ip" > "$fdfs_conf/tracker_servers.conf"
sed -i -E -e "s|^base_path[[:space:]]*=.*|base_path = $fdfs_run/tracker|" \
  -e 's|^reserved_storage_space[[:space:]]*=.*|reserved_storage_space = 5%|' \
  "$fdfs_conf/tracker.conf"
sed -i -E -e "s|^base_path[[:space:]]*=.*|base_path = $fdfs_run/storage|" \
  -e "s|^store_path0[[:space:]]*=.*|store_path0 = $store_path|" \
  -e 's|^subdir_count_per_path[[:space:]]*=.*|subdir_count_per_path = 1|' \
  -e 's|^disk_rw_separated[[:space:]]*=.*|disk_rw_separated = false|' \
  -e 's|^disk_reader_threads[[:space:]]*=.*|disk_reader_threads = 1|' \
  -e 's|^disk_writer_threads[[:space:]]*=.*|disk_writer_threads = 0|' \
  -e 's|^check_store_path_mark[[:space:]]*=.*|check_store_path_mark = false|' \
  "$fdfs_conf/storage.conf"
sed -i -E "s|^base_path[[:space:]]*=.*|base_path = $fdfs_run/client|" "$fdfs_conf/client.conf"

LD_PRELOAD= fdfs_trackerd "$fdfs_conf/tracker.conf" start &&
LD_PRELOAD="$fdfs_preload" fdfs_storaged "$fdfs_conf/storage.conf" start
LD_PRELOAD= fdfs_monitor "$fdfs_conf/client.conf"
```

看到 storage 为 `ACTIVE` 后执行上传与下载。测试完成后停止本轮进程，再切换另一侧。

```bash
(
  cd "$fdfs_run/work" &&
  "$FASTDFS_SRC/test/gen_files" &&
  "$FASTDFS_SRC/test/test_upload" 0 "$fdfs_conf/client.conf" &&
  "$FASTDFS_SRC/test/test_download" 0 "$fdfs_conf/client.conf" &&
  cat upload/stat_by_overall.0 download/stat_by_overall.0
)

LD_PRELOAD="$fdfs_preload" fdfs_storaged "$fdfs_conf/storage.conf" stop
LD_PRELOAD= fdfs_trackerd "$fdfs_conf/tracker.conf" stop
```

### MySQL

每侧使用独立数据目录、Unix socket 和同一组 InnoDB 参数。关闭 native AIO、binlog 和缓冲池预热，读写 I/O 线程各设为 1。示例使用本机 socket 和测试账号，启动时关闭网络监听。

在第一终端选择一侧，初始化新的测试目录后以前台方式启动 `mysqld`。

```bash
backend=linux
case "$backend" in
  linux) mysql_preload=''; datadir="$LINUX_BENCH_ROOT/mysql" ;;
  zvfs)  mysql_preload="$YQSTORE_LIB"; datadir="/zvfs/mysql-$RUN_ID" ;;
esac

run_dir="/run/yqstore-mysql-$backend"
install -d -m 0700 "$run_dir"
mysql_opts=(
  --no-defaults --user=root --basedir="$MYSQL_PREFIX" --datadir="$datadir"
  --innodb-use-native-aio=OFF --innodb-read-io-threads=1 --innodb-write-io-threads=1
  --innodb-buffer-pool-load-at-startup=OFF --innodb-buffer-pool-dump-at-shutdown=OFF
  --skip-log-bin
)

LD_PRELOAD="$mysql_preload" "$MYSQL_PREFIX/bin/mysqld" "${mysql_opts[@]}" --initialize-insecure &&
LD_PRELOAD="$mysql_preload" "$MYSQL_PREFIX/bin/mysqld" "${mysql_opts[@]}" \
  --skip-networking --mysqlx=0 --socket="$run_dir/mysql.sock" --pid-file="$run_dir/mysqld.pid"
```

在第二终端选同一侧，设置相同的 `MYSQL_PREFIX`。`mysqladmin ping` 成功后运行 `mysqlslap`，压测完成后正常关库，再对另一侧重复。

```bash
backend=linux
MYSQL_PREFIX="$PWD/third_party/mysql/install"
socket="/run/yqstore-mysql-$backend/mysql.sock"

LD_PRELOAD= "$MYSQL_PREFIX/bin/mysqladmin" --no-defaults -uroot -S "$socket" ping &&
LD_PRELOAD= "$MYSQL_PREFIX/bin/mysqlslap" --no-defaults -uroot --socket="$socket" \
  --create-schema=mysqlslap_bench --engine=InnoDB \
  --auto-generate-sql --auto-generate-sql-load-type=mixed \
  --concurrency=1 --iterations=3 --number-of-queries=10000

LD_PRELOAD= "$MYSQL_PREFIX/bin/mysqladmin" --no-defaults -uroot -S "$socket" shutdown
```

更多实现细节、火焰图与原始运行记录见 [LearnSpdk.md](docs/LearnSpdk.md)。
