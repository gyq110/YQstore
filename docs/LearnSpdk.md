> 当前构建和运行入口见 [README](../README.md)。旧终端输出保留测试当时的路径。

# 了解整个的存储体系
![alt text](images/image.png)
# 认识spdk
## nvme bdev blob blobstore channel



## spdk提供的是一种异步回调的机制
## posix提供的是一种同步的机制
## fd的定义和机制的实现

# 理清基础代码

## setup
1. 这里干了几件事，配置opts，配置log日志，创建局线程，loadjson
2. 这里比较难理解的就是opt是啥，还有就是我们的json是啥
3. opt干了啥，初始化了一些spdk的选项
4. json配置了啥，这个没有看懂
## 我们的所有spdk的接口代码都是回调吗，我们这里真的需要回调吗

1. 来看一下我的理解，首先如果是纯start，那就是一直回调，这里回调是啥呢，就是我使用一个spdk的接口，然后会让我输入一个函数指针和函数参数，这个就是我们这个函数执行完之后然后回调的下一个函数，这里真的是异步吗，为啥spdk要这样设计，我们执行完回到我们之前这个函数不行吗

2. 首先我们来看没有异步改同步，光异步的版本，我们的流程是在start里面调entry，然后entry里面回调open，然后open里面回调write，然后write里面回调read，read里面回调close，你说是异步的，那步骤就是我们在entry执行函spdk函数，然后立刻返回，真正在另一个线程里面执行，然后另一个线程执行完之后，然后会回调我们的open操作，我们写的函数，这样写其实就是串行执行的，不信你看，我每次cb都是在一个函数的末尾执行的，所以我一个函数执行到回调之后就结束了，那就是我entry执行我写的函数，然后到回调，去另一个线程执行spdk的代码，然后我们当前的函数已经执行完了，然后我们要等到spdk执行完，才会调用我们的线程的open的函数，如果我们想要真的提高性能，那就要在我们调用回调函数之后再执行，不依赖于上面回调函数的代码，不然回调里面的创建线程，销毁线程其实是没有必要的开销

## spdk里面的loop和异步的执行

![这个是我自己画的对spdk的异步理解图](images/image-1.png)

1. 那就是首先loop，然后poll查看有没有事件完成，然后调用完成事件的回调函数，然后回调函数里面有spdk相关的回调函数的话会执行cpu相关的，io事件提交完之后注册poll，然后完成下面的代码，然后执行完回到loop，然后poll一下，看一下提交的io事件完成没有，完成了就调用回调函数
2. 那我们执行回调的时候就要想了，我们啥时候执行回调，为啥我们这里会出现回调嵌套的问题，归根结底就是因为依赖，我们的每一个下一个回调函数会依赖上一个回调函数的结果，就像write依赖open，read依赖write，我们的异步回调解决的是IO的等待时间，我们可以专注于完成cpu的任务，但是现在我们如果实现接口的时候把异步变同步会产生啥结果，按照我们的代码，异步改同步，我们使用同步的接口的时候肯定是一步依赖一步的，我们把app改成env我们改变了啥呢，如果我们想以前app一样有loop的话，那就是改同步会有很多cpu空转，那env解决了哪些问题呢

## 从异步到同步
### 从app到env
1. 在我们的app里面，是先进行env_int然后进入loop_run然后我们以后这个reactor就会一直循环poll，调用回调函数，然后再循环，如果我们把app从异步改成同步，按道理来说也是可以写的，需要我们在另开一个线程，然后执行这个reactorloop，然后我们在这个接口层调用接口的时候就是想这个poll投递函数事件，然后在这个reactor里面执行，这样在我们不想这个reactor投递的时候就会出现reator空转消耗cpu的状况
2. 然后我们现在是干啥呢，我们另开一个线程，然后当我们需要调用回调函数的时候，我们一个线程执行函数操作，等待cpu运行和io运行结束，然后另一个线程while空转检查这个操作是否运行结束
3. 但是这样就有一个问题，如果我们是同步的，为啥spdk只提供异步的调用方案，或者说，我们一般不使用spdk从异步改同步，spdk的异步决定它可以批量的操作，但是改成同步的，串行的，而且我们需要自己消耗cpu判断是否异步事件结束，如果是原生的同步，不是异步改同步，IO操作的时候都需要等，但是异步改同步会消耗cpu资源


## 了解之后我们我们需要做的是先把这个的基础版代码实现
1. 实现file->fd的映射于fd的管理
2. 完成简单语义纠正
3. 完成mount，open，write，read，close，unmount的hook与接口的LD_PRELOAD成功运行简单的文件读写demo


### fd

1. 首先来看fd如何设计，我们之前的dpdk里面我们的项目里面的fd就是每次按位图分配和归还，然后我们在shim的时候通过设置偏移来和我们实际项目有的使用我们fd有的使用内核的fd分开，这样的设计对吗，我们在这里还使用这个方法吗，有没有更好的方法，之前我们实现dpdk的时候由于这个fd我们经常把内核的我们的搞混，而且后面我们管理也特别费劲，这里我想的是我们直接全部使用内核的fd，这样就不会和内核的fd产生冲突，我们也不用管理，使用eventfd获得fd
2. 



# 完成第一版需求
1. opendir seekposixaip接口的实现
2. 用fio可以测试spdk的性能
3. 编译成一个动态库.so
4. 把rockdb，用ld跑
5. 把postgresql跑到上面
6. fastdfs跑到上面


初始化成功之后，我们一个全流程跑通了，我们的需求开始了，首先接口老师没有明确说，那就再跑程序时候看程序需要哪个接口，我们实现哪个接口，动态库我们已经编译过了，接下来就是fio，
# 实现步骤
1. 下载好这些软件之后，我们就要开始实现具体代码了，首先我们需要干啥，就是把我们的



# 接口实现


## lseek、pread、pwrite

## stat、`fstat`、`access`


## mkdir、`opendir`、`readdir`、`closedir`


## 	rename、`unlink`、`truncate/ftruncate`

## fsync、`fdatasync`

## fcntl 的文件加锁和解锁


# fio

这里我们使用fio测的时候引擎使用的sync这个同步引擎

## fio的可选引擎
### sync
这里这个就是fio跑我们的.so库的时候，使用的同步引擎



### fsync
### io_uring
### bdev
### nvme

## 需要我们实现的接口


### open64
#### 这个open64和open的区别就是open支持大文件，这里我们来了解一下这个open
1. 三个参数，第一个是文件的路径和名称，后面一个是flags，一个是mode，flags决定怎样打开文件，mode决定打开我们新建文件的权限
2. flags里面常用的宏
```shell

O_RDONLY    只读
O_WRONLY    只写
O_RDWR      可读可写
O_CREAT     文件不存在时创建
O_CLOEXEC   在执行exec时候，新程序自动关闭fd
O_LARGEFILE 大文件支持标志
O_TMPFILE   在指定的目录中创建一个暂时没有名字的普通文件
O_APPEND    每次都写入到文件末尾
```
3. mode的选择
```shell
0     6       4       4
八进制 所有者   所属组   其他用户
      读+写    只读     只读

```
每组权限中
- 读：4
- 写：2
- 执行：1


### lseek
1. 首先要偏移，我们首先要记录偏移，然后fio里面通过lseek来控制偏移,首先就是给我的文件结构体添加一个偏移位，然后我们是想lseek的时候就是设置这个offset偏移字段，实现之后就是更改我们的读和写
2. 首先就是我们读和写的时候调用的spdk的spdk_blob_io_read/spdk_blob_io_write这里面有一个设置偏移的参数，这里每一个偏移单位是我们的文件系统的file->fs->unit_size，所以我们调用spdk_blob_io_write偏移的时候偏移file->offset/file->fs->unit_size然后在我们的write和read里面拷贝和读的时候偏移file->offset%file->fs->unit_size
3. 这里读有一个隐藏的机制，就是我们写的话一次是要把一个unit_size都写进去，如果我们一次只写小于unit_size的大小的数据，会把里面的其他数据覆盖成脏数据，所以这我们写的时候如果小于unitsize的时候需要先把这个unit里面的数据读出来，然后把我们要写的数据复制过去，然后把这一整个unitsize大小的数据写进去


### stat

这个就是查看文件的信息，文件大小，权限，块大小这些

### pread/pwrite

这俩个函数就是lseek->read\write->lseek,然后我们的测试了一下fio使用psync和sync，测试都通过了，但是老师说我们的数据还没有落盘


## 接口实现完之后数据落盘操作
1. 改了一个zvfs.json的设置
2. 改了一下entry里面的名称从Malloc改成Nvme01


## 性能测测试

### 第一次打开页缓存，direct=0
```shell

[global]
ioengine=psync
thread=1
numjobs=1
iodepth=1

filename=/zvfs/a.txt
rw=write
bs=512
size=1m
time_based=1
runtime=30

create_on_open=1
fallocate=none
create_fsync=0
invalidate=0
fadvise_hint=0
direct=0
disk_util=0
unlink=0

group_reporting=1

[write-test]

```
- 走spdk
```shell
gyq2@gyq2:~/spdk/examples/zvfs$ sudo LD_PRELOAD=./libstore.so /home/gyq2/src/fio/fio ./zvfs_sync.fio 
write-test: (g=0): rw=write, bs=(R) 512B-512B, (W) 512B-512B, (T) 512B-512B, ioengine=psync, iodepth=1
fio-3.35
Starting 1 thread
[2026-11-06 04:53:39.178061] nvme_qpair.c: 310:spdk_nvme_qpair_print_command: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] IDENTIFY (06) qid:0 cid:191 nsid:0 cdw10:00000006 cdw11:00000000 PRP1 0x1e6e1d000 PRP2 0x0
[2026-11-06 04:53:39.178230] nvme_qpair.c: 543:spdk_nvme_qpair_print_completion_ext: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] INVALID FIELD (00/02) qid:0 cid:191 cdw0:00000000 sqhd:0007 p:1 m:0 dnr:0
Jobs: 1 (f=1): [W(1)][100.0%][w=5296KiB/s][w=10.6k IOPS][eta 00m:00s]
write-test: (groupid=0, jobs=1): err= 0: pid=5970: Fri Nov  6 04:54:08 2026
  write: IOPS=10.6k, BW=5300KiB/s (5427kB/s)(155MiB/30001msec); 0 zone resets
    clat (usec): min=43, max=4254, avg=92.00, stdev=34.93
     lat (usec): min=43, max=4254, avg=92.21, stdev=34.95
    clat percentiles (usec):
     |  1.00th=[   69],  5.00th=[   75], 10.00th=[   76], 20.00th=[   80],
     | 30.00th=[   81], 40.00th=[   81], 50.00th=[   82], 60.00th=[   83],
     | 70.00th=[   85], 80.00th=[   94], 90.00th=[  118], 95.00th=[  157],
     | 99.00th=[  233], 99.50th=[  269], 99.90th=[  383], 99.95th=[  437],
     | 99.99th=[  766]
   bw (  KiB/s): min= 2164, max= 5480, per=100.00%, avg=5306.24, stdev=435.39, samples=59
   iops        : min= 4328, max=10960, avg=10612.49, stdev=870.75, samples=59
  lat (usec)   : 50=0.07%, 100=84.15%, 250=15.09%, 500=0.66%, 750=0.02%
  lat (usec)   : 1000=0.01%
  lat (msec)   : 2=0.01%, 4=0.01%, 10=0.01%
  cpu          : usr=99.24%, sys=0.34%, ctx=192, majf=1, minf=2370
  IO depths    : 1=100.0%, 2=0.0%, 4=0.0%, 8=0.0%, 16=0.0%, 32=0.0%, >=64=0.0%
     submit    : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     complete  : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     issued rwts: total=0,318022,0,0 short=0,0,0,0 dropped=0,0,0,0
     latency   : target=0, window=0, percentile=100.00%, depth=1

Run status group 0 (all jobs):
  WRITE: bw=5300KiB/s (5427kB/s), 5300KiB/s-5300KiB/s (5427kB/s-5427kB/s), io=155MiB (163MB), run=30001-30001msec

```
- 走内核的文件系统
```shell
gyq2@gyq2:~/spdk/examples/zvfs$ /home/gyq2/src/fio/fio ./zvfs_sync.fio
write-test: (g=0): rw=write, bs=(R) 512B-512B, (W) 512B-512B, (T) 512B-512B, ioengine=psync, iodepth=1
fio-3.35
Starting 1 thread
Jobs: 1 (f=1): [W(1)][100.0%][w=187MiB/s][w=383k IOPS][eta 00m:00s]
write-test: (groupid=0, jobs=1): err= 0: pid=6280: Fri Nov  6 04:59:26 2026
  write: IOPS=396k, BW=193MiB/s (203MB/s)(5804MiB/30000msec); 0 zone resets
    clat (nsec): min=1763, max=1117.9k, avg=2302.43, stdev=3033.93
     lat (nsec): min=1793, max=1117.9k, avg=2340.13, stdev=3060.32
    clat percentiles (nsec):
     |  1.00th=[  1832],  5.00th=[  1848], 10.00th=[  1864], 20.00th=[  1896],
     | 30.00th=[  1928], 40.00th=[  1960], 50.00th=[  2040], 60.00th=[  2320],
     | 70.00th=[  2384], 80.00th=[  2448], 90.00th=[  2576], 95.00th=[  2768],
     | 99.00th=[  4320], 99.50th=[  5088], 99.90th=[ 25984], 99.95th=[ 74240],
     | 99.99th=[119296]
   bw (  KiB/s): min=180522, max=210104, per=100.00%, avg=198312.42, stdev=7986.32, samples=59
   iops        : min=361045, max=420208, avg=396625.17, stdev=15972.53, samples=59
  lat (usec)   : 2=46.93%, 4=51.78%, 10=1.05%, 20=0.09%, 50=0.07%
  lat (usec)   : 100=0.06%, 250=0.01%, 500=0.01%, 750=0.01%, 1000=0.01%
  lat (msec)   : 2=0.01%
  cpu          : usr=26.21%, sys=73.75%, ctx=162, majf=0, minf=0
  IO depths    : 1=100.0%, 2=0.0%, 4=0.0%, 8=0.0%, 16=0.0%, 32=0.0%, >=64=0.0%
     submit    : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     complete  : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     issued rwts: total=0,11885937,0,0 short=0,0,0,0 dropped=0,0,0,0
     latency   : target=0, window=0, percentile=100.00%, depth=1

Run status group 0 (all jobs):
  WRITE: bw=193MiB/s (203MB/s), 193MiB/s-193MiB/s (203MB/s-203MB/s), io=5804MiB (6086MB), run=30000-30000msec
```
### 第二次关闭内核的页缓存，direct=1
```shell

[global]
ioengine=psync
thread=1
numjobs=1
iodepth=1

filename=a.txt
rw=write
bs=512
size=1m
time_based=1
runtime=30

create_on_open=1
fallocate=none
create_fsync=0
invalidate=0
fadvise_hint=0
direct=1
disk_util=0
unlink=0

group_reporting=1

[write-test]

```
- 走spdk
```shell
gyq2@gyq2:~/spdk/examples/zvfs$ sudo LD_PRELOAD=./libstore.so /home/gyq2/src/fio/fio ./zvfs_sync.fio 
write-test: (g=0): rw=write, bs=(R) 512B-512B, (W) 512B-512B, (T) 512B-512B, ioengine=psync, iodepth=1
fio-3.35
Starting 1 thread
[2026-11-06 05:02:50.143396] nvme_qpair.c: 310:spdk_nvme_qpair_print_command: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] IDENTIFY (06) qid:0 cid:191 nsid:0 cdw10:00000006 cdw11:00000000 PRP1 0x1e6e1d000 PRP2 0x0
[2026-11-06 05:02:50.143555] nvme_qpair.c: 543:spdk_nvme_qpair_print_completion_ext: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] INVALID FIELD (00/02) qid:0 cid:191 cdw0:00000000 sqhd:0007 p:1 m:0 dnr:0
Jobs: 1 (f=1): [W(1)][100.0%][w=5233KiB/s][w=10.5k IOPS][eta 00m:00s]
write-test: (groupid=0, jobs=1): err= 0: pid=6665: Fri Nov  6 05:03:19 2026
  write: IOPS=10.1k, BW=5033KiB/s (5153kB/s)(147MiB/30001msec); 0 zone resets
    clat (usec): min=43, max=1562, avg=96.97, stdev=43.32
     lat (usec): min=44, max=1563, avg=97.17, stdev=43.34
    clat percentiles (usec):
     |  1.00th=[   57],  5.00th=[   74], 10.00th=[   76], 20.00th=[   80],
     | 30.00th=[   81], 40.00th=[   82], 50.00th=[   83], 60.00th=[   85],
     | 70.00th=[   91], 80.00th=[  103], 90.00th=[  141], 95.00th=[  176],
     | 99.00th=[  273], 99.50th=[  322], 99.90th=[  486], 99.95th=[  627],
     | 99.99th=[  938]
   bw (  KiB/s): min= 1826, max= 5600, per=100.00%, avg=5035.68, stdev=548.35, samples=59
   iops        : min= 3652, max=11200, avg=10071.39, stdev=1096.68, samples=59
  lat (usec)   : 50=0.24%, 100=78.05%, 250=20.32%, 500=1.31%, 750=0.06%
  lat (usec)   : 1000=0.02%
  lat (msec)   : 2=0.01%
  cpu          : usr=99.22%, sys=0.30%, ctx=440, majf=1, minf=2368
  IO depths    : 1=100.0%, 2=0.0%, 4=0.0%, 8=0.0%, 16=0.0%, 32=0.0%, >=64=0.0%
     submit    : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     complete  : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     issued rwts: total=0,301962,0,0 short=0,0,0,0 dropped=0,0,0,0
     latency   : target=0, window=0, percentile=100.00%, depth=1

Run status group 0 (all jobs):
  WRITE: bw=5033KiB/s (5153kB/s), 5033KiB/s-5033KiB/s (5153kB/s-5153kB/s), io=147MiB (155MB), run=30001-30001msec
gyq2@gyq2:~/spdk/examples/zvfs$ 
```
- 走内核
```shell

gyq2@gyq2:~/spdk/examples/zvfs$ /home/gyq2/src/fio/fio ./zvfs_sync.fio
write-test: (g=0): rw=write, bs=(R) 512B-512B, (W) 512B-512B, (T) 512B-512B, ioengine=psync, iodepth=1
fio-3.35
Starting 1 thread
Jobs: 1 (f=1): [W(1)][100.0%][w=1651KiB/s][w=3302 IOPS][eta 00m:00s]
write-test: (groupid=0, jobs=1): err= 0: pid=6517: Fri Nov  6 05:02:32 2026
  write: IOPS=3244, BW=1622KiB/s (1661kB/s)(47.5MiB/30001msec); 0 zone resets
    clat (usec): min=140, max=2958, avg=306.30, stdev=94.04
     lat (usec): min=140, max=2959, avg=306.61, stdev=94.06
    clat percentiles (usec):
     |  1.00th=[  215],  5.00th=[  231], 10.00th=[  237], 20.00th=[  247],
     | 30.00th=[  255], 40.00th=[  265], 50.00th=[  273], 60.00th=[  285],
     | 70.00th=[  306], 80.00th=[  351], 90.00th=[  437], 95.00th=[  494],
     | 99.00th=[  644], 99.50th=[  725], 99.90th=[  963], 99.95th=[ 1123],
     | 99.99th=[ 1516]
   bw (  KiB/s): min= 1397, max= 1761, per=100.00%, avg=1623.32, stdev=81.32, samples=59
   iops        : min= 2794, max= 3522, avg=3246.93, stdev=162.66, samples=59
  lat (usec)   : 250=23.87%, 500=71.38%, 750=4.34%, 1000=0.32%
  lat (msec)   : 2=0.08%, 4=0.01%
  cpu          : usr=2.08%, sys=35.14%, ctx=97286, majf=0, minf=0
  IO depths    : 1=100.0%, 2=0.0%, 4=0.0%, 8=0.0%, 16=0.0%, 32=0.0%, >=64=0.0%
     submit    : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     complete  : 0=0.0%, 4=100.0%, 8=0.0%, 16=0.0%, 32=0.0%, 64=0.0%, >=64=0.0%
     issued rwts: total=0,97324,0,0 short=0,0,0,0 dropped=0,0,0,0
     latency   : target=0, window=0, percentile=100.00%, depth=1

Run status group 0 (all jobs):
  WRITE: bw=1622KiB/s (1661kB/s), 1622KiB/s-1622KiB/s (1661kB/s-1661kB/s), io=47.5MiB (49.8MB), run=30001-30001msec
```

# rockdb
## 完整的目录结构
1. 之前我们在fio测试的时候没有文件目录系统，只是简单的对每个目录进行哈希存储，但是我们的以后的文件系统的数据库都会有创建不同的文件，创建文件夹，查找文件路径，一系列基于文件路径的操作，所以这里在兼容rockdb的前提下先把文件目录先实现了
- 多文件，多级目录
- 区分文件和目录
- 创建，查找，变量，删除，重命名
- 相对路径和绝对路径
- 重启后恢复目录和文件

2. 让AI给我建议，列出实现步骤（这个是是文件目录的实现步骤）
- 定义节点，目录项，初始化根目录
- 实现在一个目录里面查名字和插入目录项
- 实现绝对路径的逐级查找，以及父目录查找
- 实现创建目录和普通文件节点
- 分离文件节点和打开状态
- 按 /zvfs 目录边界接管路径
- 实现相对路径起点，再接 openat/chdir/getcwd
- 实现目录遍历、重命名和删除
- 保存、恢复节点和目录项
- 加入线程同步，再进行 RocksDB 接入测试


### 首先我们要把所有的文件结构体都重构一下

1. 文件系统有的是我们这次打开的信息，有的是这个文件本身的属性，还有就是缺少比如是文件夹，或者文件等信息
2. 仿照linux的机构体设计

- superblock，这个就是现在的zvfs_t一个文件系统的示例
- inode 一个文件或者文件目录本身的信息和属性
- dentry(dir entry) 父目录下名字和对象的关系
- file 这次open打开之后这次打开的信息
3. inode 


### 结构体完了之后就是解决问题，首先就是把相对应的结构体从之前的迁移过来，然后就是下面的问题
####  我们之前是在open里面直接先mount，然后通过路径找文件，然后没有找到就是创建一个file结构体，然后获取fd，这里我们之前文件就是file，但是这里我们创建需要创建inode，创建inode和创建file是不一样的，我们应该先创建inode是创建文件本身，file是记录这次打开的状态信息
这里就全放到我们inode里面实现了，我把zvfs的fd也放到inode里面了，这里我们需要设计几个问题，首先就是我们需要实现一个函数，创建文件的函数，在open的时候先寻找文件，然后在没有寻找之后如果用O_CREAT就会调用这个创建文件的接口，同时，这个创建文件的接口也应该是我们linux里面的一个接口
#### 第一部分问题
既然没有专门的创建文件的接口，那创建文件就在nopen里面同一写吧，按照我的思路，你给具体的代码，首先就是我们拿到pathname，然后我们判断我们是否mount文件系统，如果没有的话就mount，然后mount之后就是我们先通过pathname找一下，我们的文件系统里面有没有这个inode，如果没有且有O_CREAT，那就是创建inode，然后就是创建file，这个是记录我们这次打开的信息记录结构体，然后我们获取我们的fd，把这个fd和file建立映射，或者和dentry建立映射，这里我们先看第一个问题，就是如何解决第一次mount，还有这个文件系统是如何mount的，mount到底是啥，第二个就是我们要实现使用文件名查找inode功能，这里我们的inode应该是从磁盘上面读出来的，创建inode也应该加到目录树，所以要实现inode的创建接口，负责创建和落盘，和初始化，最后就是判断我们这里fd和那个结构体映射，需要解决这三个问题

1. 我们的mount
这里肯定是不对了，mount是把磁盘上的文件系统加载成当前进程能使用的状态
我们的spdkmount主要做的事情是
- 初始化spdk环境，创建我们改同步使用的线程
- 加载配置，读取nvme
- 创建加载blobstore，
- 创建IOchannel
- 恢复根目录，inode，目录项
- 然后才是进入我们的open/read/write

然后就是我们看一下这里的blobstore，我们每次open的时候我们使用了一个全局的blobstore(fs)，但是我们不可能只使用一个，所以我们需要每次open的时候挂载已有的blobstore，我们的函数也需要从spdk_bs_init改成spdk_bs_load，还有就是我们如果init一次，但是如果init一次，然后我们close之后unmount把这个关了，下一次mount的时候应该找以前的，不是重新init一个blobstore

- 我们目前只有一个fs，那我们就不需要通过不同路径的inode判断挂载那个fs，那我们就先挂载唯一的fs，然后我们在通过path找inode，

2. 

####  第二部分问题

还有就是是不是当我们的进程启动之后，在第一个调用open的时候就mount，然后会在进程结束自动unmount吗，那我们也没有调用这个unmount的接口呢，还有就是我们的blobstore是落盘了，但是我们的整个文件目录还没有落盘，整个文件目录树还没有落盘，


### 问AI的问题
1. 算了，还是我们先把思路理清楚再写吧，你写的都是啥啊，比如为啥要hash，既然我们inode编号是唯一的，用数组不是更好，还有你说在blob里面的xattr里面，然后我们加载的时候需要把所有的blob加载出来，然后取blob里面的信息，你在xattr里面存啥你都说不清楚，你取看一下linux或者其他文件系统启动是是如何加载文件目录树的，我的想法是把整个目录树存到一个blob里面，然后我们用这个blob里面每个inode的blobid找每个blob，但是这样还有有的困难，你结合一下已有的文件系统，然后给我说一下我们这里有哪些适合的方法


2. 那这样为啥不把inode_disk和这个inode直接弄成一个，我们的这个inode也不要使用指针了，这个也是内存操作，我们在加载的时候使用ino建立表，我们找的时候也通过ino找同级，上一级和下一级不就行了吗，你为啥每次都搞这么麻烦，分这么多结构体，还有这个tableio也没有用，我看不懂，直接删掉，你就改一下我们的inode，不要再建立其他结构体了


3. 这个编译错误改了，其他错误暂时不用管，我们先把整个open函数写完再说，我们现在目前是把整个mount是看起来写完了，文件树也已经加载了，这个只是open的第一步，open加载完之后就是根据pathname找文件结构体了，接下来我们聚焦于实现这个功能


### 目录结构完成的流程总结

1. 




### 实现的接口的讲解





### rockdb是啥，是如何实现的。db_bench是啥，流程是啥

#### rockdb
这个rockdb是啥呢，他用官方来看就是一个嵌入式的存储引擎，在我看来，它就是一个存储库，相当于把底层的read，write这种直接操作文件的接口进行封装，可以对键值的存储和查询等操作，我们使用的时候需要把它引入，然后通过它提供的一系列接口来操作，不是中间件，中间件是一个独立运行的进程，我们通过网路来对其进行操作
1. Memtable
，当我们写入一条键值对之后，会首先把这条数据放到我们的内存表中，而不是磁盘里，这个就是Memtable
2. WAL 这个是记录修改的日志
3. Flush是把这个内存表里的数据写如何文件的动作，SST是写出来的文件
4. Compaction是合并引用的SST，当我们以前写入苹果-》5，然后又要写入苹果-》8,就会把之前的苹果->5删点，然后把需要的东西放到苹果->8里面


#### db_bench是啥
是我们基于rockdb提供的接口实现一个测试程训
1. write，按照key自增写入
2. flush，把内存表写成sst，然后等待完成
3. readrandom，随机挑key进行查询




## 运行与调试

### ASan,TSan,UBSan这个是之前dpdk的时候没有用上的工具，导致查并发和资源泄露浪费了很多时间，今日就具体了解一下这三个是啥，并使用进去



#### ASan

1. AddressSanitizer查看内存越界和对象释放之后继续使用
2. 比如我们free(file)-->file->inode-->ASan就会报错heap-used-after-free
3. 底层原理，维护一份shadowmemory，给地址做标记的表，用一个字节记录8个程序内存字节的可访问状态，对象边缘和刚释放的内存会标记为不可访问，插入的检查会在读写的时候查看这些标记


#### TSan
1. ThreadSanitizer查看数据竞争
2. tsan会记录线程读写了哪些地址，会跟踪算，原子操作等同步时间，它判断俩个线程对统一地址的访问有没有被同步排出先后顺心，如果没有，且至少有一边在写，就可能报data race，把俩边的调用栈都打印出来



#### UBSan
1. UndefinedBehaviorSanitizer查C/C++语言规则被违反的地方
2. 比如我们off_t end=offset+length如果超过off_t的表示范围，编译器就会给加法插入溢出检查，出错是报告具体行和操作数，也能用来检查非法位移，解引用为对齐指针等问题




#### LSan
1. LeakSanitizer查丢失引用的堆内存
2. 这里是进程正常退出是，LSan从全局变量1，线程栈等位置沿着指针栈找还的内存，报告哪些已分配但是找不到的块，但是如果是我们的blob没有释放，这些是不会报错的，我们需要看proc/pid/fd和blob的创建，回收是否配对


### 运行指令与运行结结果
- 由于我们是在单线程里面，接口写完没有太大的问题，测试也跑过了，编译也通过了，没有上面说的问题

#### 运行指令
1. linux

- 写操作和flush落盘操作
```shell
LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench   --db=/tmp/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
```

- 随机读操作
```shell

LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench --db=/tmp/rocksdb-bench --benchmarks=readrandom --use_existing_db=1 --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
```

2. zvfs

- 写操作和flush落盘操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so /home/gyq2/src/rocksdb/db_bench   --db=/zvfs/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
```

- 随机读操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so /home/gyq2/src/rocksdb/db_bench --db=/zvfs/rocksdb-bench --benchmarks=readrandom --use_existing_db=1   --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
```
3. 指令解析
- LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so 这个是要链接的库
- /home/gyq2/src/rocksdb/db_bench这里是我们测试的可执行文件
- --db="$/tmp/rocksdb-kernel-sync-100k-$(date +%s)" 这个是我们数据库产生的文件要存储的地方
- --benchmarks=fillseq,flush这里是我们要测试哪些功能，fillseq是key递增的生成数据存储 flush是把存储的数据落盘
- --num=100000 这个是写入多少键值
- --compression_type=none关闭sst的数据压缩
- --histogram=1这个是输出延迟分布，我们关注的p99就是99%的数据在多少时间里面完成
- --sync=1这个是同步操作，我们操作一次就进行落盘


#### 运行结果以及性能分析
1. linux
- fillseq flush
```shell

root@gyq2:/home/gyq2/spdk/examples/zvfs# LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench   --db=/tmp/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
Set seed to 1794221214633358 because --seed was 0
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
RocksDB:    version 10.10.1
Date:       Mon Nov  9 10:46:54 2026
CPU:        8 * AMD Ryzen 9 8945HX with Radeon Graphics
CPUCache:   1024 KB
Keys:       16 bytes each (+ 0 bytes user-defined timestamp)
Values:     100 bytes each (50 bytes after compression)
Entries:    100000
Prefix:    0 bytes
Keys per prefix:    0
RawSize:    11.1 MB (estimated)
FileSize:   6.3 MB (estimated)
Write rate: 0 bytes/second
Read rate: 0 ops/second
Compression: NoCompression
Compression sampling rate: 0
Memtablerep: SkipListFactory
Perf Level: 1
------------------------------------------------
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
DB path: [/tmp/rocksdb-bench]
fillseq      :     882.289 micros/op 1133 ops/sec 88.229 seconds 100000 operations;    0.1 MB/s
Microseconds per write:
Count: 100000 Average: 882.2929  StdDev: 212.33
Min: 483  Median: 825.6344  Max: 20505
Percentiles: P50: 825.63 P75: 1059.38 P99: 1768.76 P99.9: 1893.62 P99.99: 3050.00
------------------------------------------------------
(     380,     580 ]     1444   1.444%   1.444% 
(     580,     870 ]    57326  57.326%  58.770% ###########
(     870,    1300 ]    36851  36.851%  95.621% #######
(    1300,    1900 ]     4325   4.325%  99.946% #
(    1900,    2900 ]       43   0.043%  99.989% 
(    2900,    4400 ]       10   0.010%  99.999% 
(   14000,   22000 ]        1   0.001% 100.000% 

flush memtable
root@gyq2:/home/gyq2/spdk/examples/zvfs# 


```
- readrandom
```shell

(    2900,    4400 ]       10   0.010%  99.999% 
(   14000,   22000 ]        1   0.001% 100.000% 

flush memtable
root@gyq2:/home/gyq2/spdk/examples/zvfs# LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench --db=/tmp/rocksdb-bench --benchmarks=readrandom --use_existing_db=1 --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
Set seed to 1794221337727283 because --seed was 0
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
RocksDB:    version 10.10.1
Date:       Mon Nov  9 10:48:57 2026
CPU:        8 * AMD Ryzen 9 8945HX with Radeon Graphics
CPUCache:   1024 KB
Keys:       16 bytes each (+ 0 bytes user-defined timestamp)
Values:     100 bytes each (50 bytes after compression)
Entries:    100000
Prefix:    0 bytes
Keys per prefix:    0
RawSize:    11.1 MB (estimated)
FileSize:   6.3 MB (estimated)
Write rate: 0 bytes/second
Read rate: 0 ops/second
Compression: NoCompression
Compression sampling rate: 0
Memtablerep: SkipListFactory
Perf Level: 1
------------------------------------------------
DB path: [/tmp/rocksdb-bench]
readrandom   :       1.032 micros/op 968816 ops/sec 30.001 seconds 29064999 operations;  107.2 MB/s (29064999 of 29064999 found)

Microseconds per read:
Count: 29064999 Average: 1.0322  StdDev: 1.65
Min: 0  Median: 0.5393  Max: 958
Percentiles: P50: 0.54 P75: 0.81 P99: 1.97 P99.9: 5.99 P99.99: 91.94
------------------------------------------------------
[       0,       1 ] 26947805  92.716%  92.716% ###################
(       1,       2 ]  1882496   6.477%  99.193% #
(       2,       3 ]   136274   0.469%  99.661% 
(       3,       4 ]    52872   0.182%  99.843% 
(       4,       6 ]    16592   0.057%  99.900% 
(       6,      10 ]     3723   0.013%  99.913% 
(      10,      15 ]     1390   0.005%  99.918% 
(      15,      22 ]    12285   0.042%  99.960% 
(      22,      34 ]     1936   0.007%  99.967% 
(      34,      51 ]     1119   0.004%  99.971% 
(      51,      76 ]     3685   0.013%  99.983% 
(      76,     110 ]     4087   0.014%  99.997% 
(     110,     170 ]      562   0.002%  99.999% 
(     170,     250 ]      141   0.000% 100.000% 
(     250,     380 ]       24   0.000% 100.000% 
(     380,     580 ]        6   0.000% 100.000% 
(     580,     870 ]        1   0.000% 100.000% 
(     870,    1300 ]        1   0.000% 100.000% 

root@gyq2:/home/gyq2/spdk/examples/zvfs# 
```
2. zvfs
- fillseq flush
```shell

root@gyq2:/home/gyq2/spdk/examples/zvfs# LD_PRELOAD=/home/gyq2/spdk/examples/zvfs/libstore.so /home/gyq2/src/rocksdb/db_bench   --db=/zvfs/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
Set seed to 1794221399811272 because --seed was 0
[2026-11-09 10:50:01.726296] nvme_qpair.c: 310:spdk_nvme_qpair_print_command: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] IDENTIFY (06) qid:0 cid:191 nsid:0 cdw10:00000006 cdw11:00000000 PRP1 0x1dda1d000 PRP2 0x0
[2026-11-09 10:50:01.730435] nvme_qpair.c: 543:spdk_nvme_qpair_print_completion_ext: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] INVALID FIELD (00/02) qid:0 cid:191 cdw0:00000000 sqhd:0007 p:1 m:0 dnr:0
[2026-11-09 10:50:01.752584] blobstore.c:4986:bs_recover: *NOTICE*: Performing recovery on blobstore
[2026-11-09 10:50:01.752856] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x0
[2026-11-09 10:50:01.753257] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x2
[2026-11-09 10:50:01.753582] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x4
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
RocksDB:    version 10.10.1
Date:       Mon Nov  9 10:50:03 2026
CPU:        8 * AMD Ryzen 9 8945HX with Radeon Graphics
CPUCache:   1024 KB
Keys:       16 bytes each (+ 0 bytes user-defined timestamp)
Values:     100 bytes each (50 bytes after compression)
Entries:    100000
Prefix:    0 bytes
Keys per prefix:    0
RawSize:    11.1 MB (estimated)
FileSize:   6.3 MB (estimated)
Write rate: 0 bytes/second
Read rate: 0 ops/second
Compression: NoCompression
Compression sampling rate: 0
Memtablerep: SkipListFactory
Perf Level: 1
------------------------------------------------
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
DB path: [/zvfs/rocksdb-bench]
fillseq      :     218.325 micros/op 4580 ops/sec 21.833 seconds 100000 operations;    0.5 MB/s
Microseconds per write:
Count: 100000 Average: 218.3271  StdDev: 110.83
Min: 89  Median: 167.7207  Max: 4831
Percentiles: P50: 167.72 P75: 289.19 P99: 656.37 P99.9: 1108.58 P99.99: 1900.00
------------------------------------------------------
(      76,     110 ]      567   0.567%   0.567% 
(     110,     170 ]    51385  51.385%  51.952% ##########
(     170,     250 ]    15243  15.243%  67.195% ###
(     250,     380 ]    25888  25.888%  93.083% #####
(     380,     580 ]     5626   5.626%  98.709% #
(     580,     870 ]     1105   1.105%  99.814% 
(     870,    1300 ]      155   0.155%  99.969% 
(    1300,    1900 ]       21   0.021%  99.990% 
(    1900,    2900 ]        7   0.007%  99.997% 
(    2900,    4400 ]        2   0.002%  99.999% 
(    4400,    6600 ]        1   0.001% 100.000% 

flush memtable
root@gyq2:/home/gyq2/spdk/examples/zvfs# 


```
- readrandom
```shell

root@gyq2:/home/gyq2/spdk/examples/zvfs# LD_PRELOAD=/home/gyq2/spdk/examples/zvfs/libstore.so /home/gyq2/src/rocksdb/db_bench --db=/zvfs/rocksdb-bench --benchmarks=readrandom --use_existing_db=1   --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
Set seed to 1794221521148633 because --seed was 0
[2026-11-09 10:52:01.394863] nvme_qpair.c: 310:spdk_nvme_qpair_print_command: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] IDENTIFY (06) qid:0 cid:191 nsid:0 cdw10:00000006 cdw11:00000000 PRP1 0x1dda1d000 PRP2 0x0
[2026-11-09 10:52:01.395007] nvme_qpair.c: 543:spdk_nvme_qpair_print_completion_ext: *NOTICE*: [0000:03:00.0,cntlid:0,qid:0,qpair:0x2000160fbea0,ENABLED] INVALID FIELD (00/02) qid:0 cid:191 cdw0:00000000 sqhd:0007 p:1 m:0 dnr:0
[2026-11-09 10:52:01.415180] blobstore.c:4986:bs_recover: *NOTICE*: Performing recovery on blobstore
[2026-11-09 10:52:01.415564] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x0
[2026-11-09 10:52:01.415926] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x2
[2026-11-09 10:52:01.416209] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x4
[2026-11-09 10:52:01.416478] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x6
[2026-11-09 10:52:01.416800] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x8
[2026-11-09 10:52:01.417034] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0xa
[2026-11-09 10:52:01.417343] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0xc
[2026-11-09 10:52:01.417563] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0xe
[2026-11-09 10:52:01.417985] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x12
[2026-11-09 10:52:01.418285] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x14
[2026-11-09 10:52:01.418648] blobstore.c:4933:bs_load_replay_md_cpl: *NOTICE*: Recover: blob 0x16
Initializing RocksDB Options from the specified file
Initializing RocksDB Options from command-line flags
Integrated BlobDB: blob cache disabled
RocksDB:    version 10.10.1
Date:       Mon Nov  9 10:52:03 2026
CPU:        8 * AMD Ryzen 9 8945HX with Radeon Graphics
CPUCache:   1024 KB
Keys:       16 bytes each (+ 0 bytes user-defined timestamp)
Values:     100 bytes each (50 bytes after compression)
Entries:    100000
Prefix:    0 bytes
Keys per prefix:    0
RawSize:    11.1 MB (estimated)
FileSize:   6.3 MB (estimated)
Write rate: 0 bytes/second
Read rate: 0 ops/second
Compression: NoCompression
Compression sampling rate: 0
Memtablerep: SkipListFactory
Perf Level: 1
------------------------------------------------
DB path: [/zvfs/rocksdb-bench]
readrandom   :       1.111 micros/op 900354 ops/sec 30.000 seconds 27010999 operations;   99.6 MB/s (27010999 of 27010999 found)

Microseconds per read:
Count: 27010999 Average: 1.1107  StdDev: 8.53
Min: 0  Median: 0.5394  Max: 16469
Percentiles: P50: 0.54 P75: 0.81 P99: 1.98 P99.9: 8.18 P99.99: 466.05
------------------------------------------------------
[       0,       1 ] 25037945  92.695%  92.695% ###################
(       1,       2 ]  1742515   6.451%  99.146% #
(       2,       3 ]   132795   0.492%  99.638% 
(       3,       4 ]    53589   0.198%  99.837% 
(       4,       6 ]    16397   0.061%  99.897% 
(       6,      10 ]     1368   0.005%  99.902% 
(      10,      15 ]     1290   0.005%  99.907% 
(      15,      22 ]    10941   0.041%  99.948% 
(      22,      34 ]     2047   0.008%  99.955% 
(      34,      51 ]     1290   0.005%  99.960% 
(      51,      76 ]     3523   0.013%  99.973% 
(      76,     110 ]     3592   0.013%  99.986% 
(     110,     170 ]      500   0.002%  99.988% 
(     170,     250 ]      131   0.000%  99.989% 
(     250,     380 ]       35   0.000%  99.989% 
(     380,     580 ]      790   0.003%  99.992% 
(     580,     870 ]     1803   0.007%  99.998% 
(     870,    1300 ]      391   0.001% 100.000% 
(    1300,    1900 ]       52   0.000% 100.000% 
(    1900,    2900 ]        4   0.000% 100.000% 
(   14000,   22000 ]        1   0.000% 100.000% 

root@gyq2:/home/gyq2/spdk/examples/zvfs# 
```









#### 清理磁盘的指令



# postgresql

## 首先依旧了解一下这个是啥
postgresql是一个存储中间件，和mysql差不多，是一个自己运行的进程，然后我们通过自己的程序连接发送sql语句来操作这个数据库，我们使用zvfs来承接存储功能，使用psbench连接来测试性能


## ok呀，这个postgresql也是做不了了
原因：postgresql由于安全方面的考虑，不能使用root权限去运行，但是我们的spdk由于我们需要启动驱动和配置大页，所以我们需要使用root权限，由于这个问题，我们测试的这个关系型数据库就不能使用这个postgresql，于是我们就换了mysql


# FastDFS

## 首先了解一下这个fastdfs是啥
这个fastdfs是在文件系统之上跑的一个独立的文件传输系统，是一个独立的进程，所以我们想要跑的话就需要让fastdfs跑在我们的zvfs和linux上的ext4，里面然后我们需要再跑一个bench去给我们的这个fastdfs上传和下载文件，然后输出传输性能


## 实现步骤

1. 这里就实现了俩个接口statvfs64，chdir
2. 然后就是测试了

## 性能测试
### 总体步骤
1. 配置conf
2. 使用zvfs或者linux跑fastdfs
3. 启动bench测试性能
4. 关闭fastdfs
5. zvfs使用我们自己写的程序清楚所有blobstore里面的数据，linux使用rm删除就行了，便于下一次测试





### 性能展示

1. zvfs
- 测试linux首先把我们的/etc/fdfs/storage.conf 里面的store_path0改成/zvfs/

- 启动fastdfs
```shell
mkdir -p /tmp/fastdfs && fdfs_trackerd /etc/fdfs/tracker.conf start &&
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so fdfs_storaged /etc/fdfs/storage.conf start
```
- 启动bench测试upload
```shell
mkdir -p /tmp/bench && cd /tmp/bench &&
/home/gyq2/src/fastdfs/test/gen_files &&
/home/gyq2/src/fastdfs/test/test_upload 0 /etc/fdfs/client.conf
```
- 展示upload的性能
```shell
root@gyq2:/tmp/bench/download# mkdir -p /tmp/bench && cd /tmp/bench &&
/home/gyq2/src/fastdfs/test/gen_files &&
/home/gyq2/src/fastdfs/test/test_upload 0 /etc/fdfs/client.conf
done.
root@gyq2:/tmp/bench# process 0, time used: 81s

root@gyq2:/tmp/bench# cd upload/
root@gyq2:/tmp/bench/upload# cat stat_by_overall.0 
#total_count success_count  time_used(s)
6556 6556 81
root@gyq2:/tmp/bench/upload# cat stat_by_file_type.0 
#file_type total_count success_count time_used(ms)
5K 5000 5000 12476
50K 1000 1000 10287
200K 500 500 18480
1M 50 50 9100
10M 5 5 9086
100M 1 1 18304
root@gyq2:/tmp/bench/upload# 
```
- 运行download的指令
```shell
/home/gyq2/src/fastdfs/test/test_download 0 /etc/fdfs/client.conf
```
- 展示download的性能
```shell
root@gyq2:/tmp/bench/upload# cd ..
root@gyq2:/tmp/bench# /home/gyq2/src/fastdfs/test/test_download 0 /etc/fdfs/client.conf
root@gyq2:/tmp/bench# cat ./download/stat_by_overall.0 
#total_count success_count  time_used(s)

20000 20000 118
root@gyq2:/tmp/bench# cat ./download/stat_by_overall.0 
#total_count success_count  time_used(s)
30000 30000 178
root@gyq2:/tmp/bench# cat ./download/stat_by_overall.0 
#total_count success_count  time_used(s)
40000 40000 235
root@gyq2:/tmp/bench# cat ./download/stat_by_overall.0 
#total_count success_count  time_used(s)
40000 40000 235
root@gyq2:/tmp/bench# process 0, time used: 300s

root@gyq2:/tmp/bench# cat ./download/stat_by_overall.0 
#total_count success_count  time_used(s)
50713 50713 300
root@gyq2:/tmp/bench# cat ./download/stat_by_file_type.0 
#file_type total_count success_count time_used(ms)
5K 38980 38980 38527
50K 7368 7368 58318
200K 3988 3988 125076
1M 377 377 60185
10M 0 0 0
100M 0 0 0
root@gyq2:/tmp/bench# 
```
- 如需重置测试盘，先停止访问该盘的 ZVFS 进程，再重新初始化 Blobstore。这个操作会清空盘上原有的 ZVFS 数据。
```shell
/home/gyq2/spdk/examples/YQstore/bin/clear_all_inode
```
- 关闭我们的fastdfs
```shell
fdfs_storaged /etc/fdfs/storage.conf stop && fdfs_trackerd /etc/fdfs/tracker.conf stop
```



2. linux
- 测试linux首先把我们的/etc/fdfs/storage.conf 里面的store_path0改成/tmp/
- 启动fastdfs的指令
```shell
mkdir -p /tmp/fastdfs && fdfs_trackerd /etc/fdfs/tracker.conf start &&fdfs_storaged /etc/fdfs/storage.conf start
```
- 开启bench测试upload上传的指令
```shell
mkdir -p /tmp/bench && cd /tmp/bench &&
/home/gyq2/src/fastdfs/test/gen_files &&
/home/gyq2/src/fastdfs/test/test_upload 0 /etc/fdfs/client.conf
```

- 上传的性能展示
```shell
root@gyq2:/tmp/bench# cat ./upload/stat_by_overall.0 
#total_count success_count  time_used(s)
6556 6556 9
root@gyq2:/tmp/bench# cat ./stat_by_file_type.0 
cat: ./stat_by_file_type.0: No such file or directory
root@gyq2:/tmp/bench# cd upload/
root@gyq2:/tmp/bench/upload# cat ./stat_by_file_type.0 
#file_type total_count success_count time_used(ms)
5K 5000 5000 838
50K 1000 1000 818
200K 500 500 1244
1M 50 50 628
10M 5 5 476
100M 1 1 1131
root@gyq2:/tmp/bench/upload# 

```
- 下载的性能展示
```shell
root@gyq2:/tmp/bench/upload# cd ..
root@gyq2:/tmp/bench# /home/gyq2/src/fastdfs/test/test_download 0 /etc/fdfs/client.conf
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
100000 100000 56
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
170000 170000 96
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
240000 240000 136
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
350000 350000 195
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
420000 420000 232
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
480000 480000 262
root@gyq2:/tmp/bench# process 0, time used: 300s

root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
549437 549437 300
root@gyq2:/tmp/bench# cd download/
root@gyq2:/tmp/bench/download# ls
fail.0  stat_by_file_type.0  stat_by_overall.0  stat_by_storage_ip.0
root@gyq2:/tmp/bench/download# cat stat_by_file_type.0 
#file_type total_count success_count time_used(ms)
5K 421812 421812 8732
50K 79877 79877 2488
200K 43296 43296 3807
1M 4452 4452 5188
10M 0 0 0
100M 0 0 0
root@gyq2:/tmp/bench/download# 

```
- 最后关闭fastdfs的指令
```shell
fdfs_storaged /etc/fdfs/storage.conf stop && fdfs_trackerd /etc/fdfs/tracker.conf stop
```

## 性能调优和分析
### 分析
这里我们测试发现我们的zvfs和我们的linux的性能差距特别大，有十倍之差，这里肯定是有问题的，我们决定使用perf来看一下是哪里出现问题了

### 性能瓶颈分析


#### 火焰图性能测试生成图
![alt text](images/image-2.png)
这里其实很明显了，我们的所有cpu几乎都在跑zvfs_write,但是我们在write里面几乎全部的cpu都被waiter里面的没有完成IO就循环poll的poll给占用了，说明我们的线程绝大部分都在等这个waiter的poll，我们这里的waiter是有问题的
#### 改法
1. 这里有俩种改法
2. 第一种就是使用缓存，把每一次接收到的数据先缓存起来，然后攒够了一次性写入
3. 异步回调，我们这里其实不是异步，因为我们的waiter是一直在等的，只有write完成这次回调，我们才会finish_true，这里我们可以直接让finish为true，然后处理下一批任务

4. 这里首先最简单的，这里的缓存我就想到是不是我们的buffer不够大，所以这里我们把每次写入一个unit，buffersize也从512变成128kb，然后改了一下write和read的批量读和写

#### 第一次修改之后的性能
- zvfs
```shell
70000 70000 50
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
100000 100000 73
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
150000 150000 109
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
200000 200000 141
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
260000 260000 184
root@gyq2:/tmp/bench# process 0, time used: 300s
root@gyq2:/tmp/bench# cat download/stat_by_overall.0 
#total_count success_count  time_used(s)
422437 422437 300
root@gyq2:/tmp/bench# cat upload/stat_by_overall.0 
#total_count success_count  time_used(s)
6556 6556 15
root@gyq2:/tmp/bench# 
```
这里可以看到，性能已经差不多了，虽然和内核比还是逊色

|性能对比(ops/s)|upload|download|
| --- | --- | --- |
|linux|6556/9|549437/300|
|zvfs|6556/15|422437/300|


# Mysql

## 兼容思路
目前是古法兼容思路，之间把我们现成的libstore直接跑mysql，然后根据mysql的报错来判断我们现在是在哪一步失败，然后解决对应的问题，实现对应的接口，或者补并发



## 遇到的第一个困难的问题
补了几个接口是，遇到了第一个不是接口缺失的问题，是我们的mysql一定会使用到多线程，所以我们这里需要处理我们并发
## 会使用到的线程
1. boot启动
2. ib_log_files_g 提供下一批redo文件，供挡枪日志写满之后切换
3. ib_io_rd/wr-1 这个是处理io操作的线程
4. ib_pg_flush_co 这个是把缓冲池里面的页刷出去
...
## 设计锁保护资源
### 设计原则：我们保护的永远是数据，而不是操作
### 我们需要保护的数据

1. 每一个inode，和存储整个inode的目录树的表inode_table
2. 我们每一次打开的file状态和file_table
3. global_thread,cwd


4. 总的来说，我们现在先粗略的保护所有可能竞态的数据有以下几个
- fs/file/inode结构体里面所有的数据
- file_table/global_thread/cwd全局的变量

### 这里我们先跑通，然后再优化的话，那就是我们先使用一把全局的大锁，再mount里面初始化，然后把使用到的先都锁起来，先不管锁的颗粒度，先跑通
1. 这里我们就只在shim接口的时候加锁和解锁，这样锁的颗粒度大，锁的操作也大，但是这样我们可以快速跑通



## 跑通并测试性能
### zvfs的测试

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
#### 测试结果
```shell
root@gyq2:/home/gyq2/spdk/examples/zvfs# /home/gyq2/src/mysql-8.0.46/install/bin/mysqlslap \
  --no-defaults -uroot --socket=/run/mysql-zvfs/mysql.sock \
  --create-schema=mysqlslap_bench --engine=InnoDB \
  --auto-generate-sql --auto-generate-sql-load-type=mixed \
  --concurrency=1 --iterations=3 --number-of-queries=10000
Benchmark
        Running for engine InnoDB
        Average number of seconds to run all queries: 13.737 seconds
        Minimum number of seconds to run all queries: 12.936 seconds
        Maximum number of seconds to run all queries: 14.262 seconds
        Number of clients running queries: 1
        Average number of queries per client: 10000
```

### linux的测试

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
#### 测试结果
```shell
root@gyq2:/home/gyq2/spdk/examples/zvfs# /home/gyq2/src/mysql-8.0.46/install/bin/mysqlslap \
  --no-defaults -uroot --socket=/run/mysql-linux-bench/mysql.sock \
  --create-schema=mysqlslap_bench --engine=InnoDB \
  --auto-generate-sql --auto-generate-sql-load-type=mixed \
  --concurrency=1 --iterations=3 --number-of-queries=10000
Benchmark
        Running for engine InnoDB
        Average number of seconds to run all queries: 16.731 seconds
        Minimum number of seconds to run all queries: 16.431 seconds
        Maximum number of seconds to run all queries: 16.985 seconds
        Number of clients running queries: 1
        Average number of queries per client: 10000
```


# 第二步

这里我们跑完之后，我们的承接工业界真实的存储项目流程是跑闭环了，但是我们使用了spdk，但是我们的性能却比内核没有提升太多，有的甚至比内核还要慢，这里我们就需要查看是哪里的问题了

## 推测
这里我们首当其冲的就是fio，这个是我们最底层的测量io性能的工具，现在我们使用这个测量是3600左右和内核差不多，但是我们第一版的时候，我们使用zvfs测的时候性能是10k左右，我们这里添加了啥，我们新建了文件树，实现了文件树的加载和存储，如果代码量cpu耗时不可能占用这么长的时间的话那我们的主要影响性能的还是在io操作耗时上，那我们哪里增加了IO耗时呢，就是文件数的load和save了，但是我们测试fio的时候真的会频繁调用save吗，我们的save会在更改inode信息的时候会被调用，这里主要是猜想，我们先使用perf测量一下，然后在决定先修改啥

## 使用perf测量
测量步骤
文件从.data(二进制)->.txt(文本)->.unfold(把文本折叠)->.svg根据栈文本生成最后的火焰图
### 这里测量性能的时候出现了一个问题，就是我发现我们采集的数据cpu里面的占用的函数全是fio和libc里面，这时候我才发现我们之前由于文件目录树没有完成，所以我们使用的a.txt分流，但是我们建成文件目录树之后，我们使用zvfs来实现分流的，但是我们这里还是使用a.txt，所以之前我们走的都是内核，所以性能才和内核几乎一模一样
使用/zvfs/a.txt之后，我们的性能已经提升到11k左右了，这里是我们改成/zvfs/a.txt之后的火焰图
![fio-火焰图](images/image-3.png)
这里可以看出，占用cpu的主要是mount和write

## 下一步
这里我们改完fio之后，我们要从新推断一下，首先我们现在的情况是
- 的fio是内核的3倍左右
- 我们的rocksdb是fillseq和flush是内核的4倍，random和内核差不多，
- 我们的fastdfs的upload是内核的一半，download和内核差不多，比内核慢一点
- mysql，我们的sql比内核快一点

### 所以这里下一步就比较明显了，就是要从fastdfs开始抓手了

## 提升fastdfs性能
首先就是使用perf测一下在跑fastdfs的时候的
- upload
![fastdfs-upload](images/image-4.png)
- download
![fastdfs-download](images/image-5.png)

## 火焰图分析
### upload
这里我们是从客户端向我们的fastdfs上传文件，我们的fastdfs经过zvfs把文件存储到我们的blobstore里面，所以主要测试的是我们的write的性能，这里我们先来看这个火焰图，我们如何看，主要就是看我们的zvfs里面实现的接口，最深里面的栈才是我们自己实现接口里面最占时间的操作
- close->table_save
- open->table_save+zvfs_open
- rename->table_save
- write->zvfs_write
#### 这里其实已经挺明显了，我们的table_save太频繁了，我们的write反而占用了很短的时间，所以这里我们要改一下我们的table_save的调用时机和调用实现方法了
### download
这个download走的是read的接口，但是我们的open里面的zvfs_open却比read都要费时间



### 分析结果和我们下一步需要改进的地方
1. table_save
2. zvfs_open


## table_save如何改
### 我们先来看我们目前table_save是如何实现的，和我们调用这个函数的调用逻辑
1. 这个save函数就是把inode_table里面的数据和fs的信息先copy到一个buffer里面，然后我们再把这个buffer写到super_blob里面，我们从火焰图table_save的上面几乎全是wait说明我们的阻塞点主要是在io操作太费时了
2. 这里主要阻塞我们调用就是我们这里看到的3个函数rename.close，open




### 解决思路
这里我先不考虑突然宕机的情况，我们如果一直是进程自动退出，而且是我们单进程的实验情况下，这里我就先把我们的open，close，rename的save先都注释掉，然后我们使用atexit在mount的时候注册一个进程退出函数，然后我们在进程退出之后在集中执行这个exit统一save
### 实验结果
就是我们的fastdfs的upload上传6556个文件从原来的16s缩短到10s，但是还是比内核的8s慢一点点
### 弊端
当然这样做肯定是有问题的，就是如果这个进程突然被终端，那我们的这个磁盘上在这次进程中创建的修改的文件信息会全部被丢失，我们使用clear_删除的时候，我们的文件目录树里面也是没有这些文件的信息，如果多次之后，我们的这个blobstore就会被这些没有办法控制的数据填满，我们正常的数据反而没有空间了

### 下一步
但是这里我们先不考虑这些弊端，我们还需要进一步的优化这里的性能，那我们接下来就需要重新使用perf采集一下我们修改完之后的数据，然后生成火焰图重新分析

![fastdfs-v2-upload](images/image-6.png)
这里可以看到，我们的的cpu里面，占用cpu最多的一个是我们的write，由于现在我们的spdk是同步的，每次读写都会同步到我们的blob，所以这个write目前不是优化的重点，那另一个open就是我们下一个优化的重点了

### open的优化
好吧，这里其实open实现很简单，也没有办法优化，我们只有创建blob和打开blob这俩次io，而且spdk也没有提供一个IO就实现创建和打开的接口，所以这里不能优化了，除非写批量打开IO，但这个是我们后面要做的




## 写的最终
首先做一个总结，之前我总是在想要把这个变成异步会更快，但是这里是我的问题，这里我们改成异步固然会快，但是内核也会变快，所以瓶颈不在同步和异步，而是我们当下的操作确实是慢，所以我暂时就没有把我们的项目改异步，而是把同步的性能先提升起来，我们改了啥，我们首先通过火焰图找到了fio低是我们的fio没有走我们的zvfs，改了之后，我们的性能提升了，然后就是我们的fastdfs还是慢，发现我们的spdk的savetable等带太长，所以我改成了save_table等到进程结束退出是统一的save，我们的fastdfsupload6550个文件的时间从18s->10s然后就是我们的fastdfs还是异步的，为了方便对照，我给fastdfs操作的文件夹添加了+S的属性，这要就是都是同步了，这个就是以后的结果了

|性能对比|linux|zvfs|
|---|---|---|
|fio|3.6K|11.1k|
|fastdfs|25s|10s|
|rocksdb|4.6k|1.1k|
|mysql|14s|16s|



## 这里写的性能是优化完了，接下来就是优化读的性能了
这里我们先看我们之前这个fastdfs的download采集的，看一下是哪些耗费cpu
![fastdfs-download](images/image-5.png)
这里可以看到最大的竟然是open，比我们的read都要多，这里肯定是不对的


### open
#### 思路
1. 这里就是我们不能每次都使用一次io来完成这个open操作了，可以增加一个缓存
2. 这里这个缓存具体如何改，我们自己使用一个数组，每一open一个blob，我们把这个open获得的blob应用俩次，然后另一个，ok思路有了，我们实现俩个函数，一个是add，一个是find，然后这俩个函数维护一个数组或者一种数据结构，然后我们在open的时候首先就是mount，然后就获得这个blob的时候创建blob正常创建，然后打开的时候我们先使用find，然后find开始找，然后如果找到的话我们就clone一个增加blob的引用，然后把这个引用返回，如果没有找到我们在open，然后把这个blob推进add，add实现我们leecode最经典的算法，最后最少使用的那个题，看一下这个数组是不是满了，如果满了，然后把最近最少使用的删掉，还要检查是不是有的blob已经被我们的reclaimunlink且没有fd引用了也删掉
3. 其实还有一个考虑点，这里看似这样实现，但是这样实现的话，我们的读的性能真的可以提升吗，我们的读主要是在rocksdb里面的随机读和fastdfs的download，我们添加这个缓存提升的是我们打开已经存在且之前已经被打开过一次我们才能直接去缓存里面找，这两个测试会触及到这个情况吗，或者说是open的主要瓶颈吗

#### 具体实现




### 测试
#### 配置修改
我们把test的文件的upload的文件数量改成了原来的两倍13112个，然后把我们download的时间从原来的300s缩短成60s，这样的话我们时间可控，重新编译



#### linux的新阶段性能


1. upload
```shell
13112 13112 51
```
上传文件使用51s
2. download
```shell
106289 106289 60
```
这里60s下载了10w个文件

#### 我们的zvfs

1. upload
![alt text](images/image-8.png)
2. download
![alt text](images/image-7.png)

### 优化完火焰图的对比
这个是我们宏开关关闭时候的火焰图
![ENABLE_CACHE 0](images/image-9.png)
这个是我们宏开关打开时候的火焰图
![alt text](images/image-10.png)
可以看出来open已经大大缩小了

### 优化read

1. 那再来看我们的这个缓存，我们使用缓存到底会不会增快，我们这里是一次拷贝多个read_buffer，我们缓存应该按照啥来缓存，首先我们一个read_buffer不能拆，就是要不我们的缓存可以把read_buffer写满，要不就不写，毕竟我们read_buffer只用一次io，如果拆散就需要copy和一次及以上的io
2. 这里具体如何做，首先这些缓存如何管理，我们需要添加指针，在inode里面添加指针，指向我们的一块空间，一个结构体链表，我们做一个函数，是向每一个inode添加我们当前读取的缓存快，我们需要把do_read改一下，改成do_read就是先读出我们缓存，如果读取不到我们再读取io，然后把这个读的内容添加到我们的链表里面，那这个链表结构体如何定义呢，这里我们的read_buffer可能有部分重复，但是我们的unit是不重复的，我们可以把一个缓存结构体包装成一个unit节点的数据，和相对于这个blob的offset，然后我们添加的时候由于我们调用添加的函数之前肯定已经查找过了，或者我们直接包装一个读缓存的函数，读到了就copy，没有读到就先io读磁盘，然后再拷贝，但是我们还需要规定淘汰机制，不然有可能最后我们所有的文件都被读到内存里面了


### read 缓存实现
1. 我们的思路是在我们的read_buffer里面，我们现在就是直接通过waiter把数据写到read_buffer里面，然后我们再使用memcpy把read_buffer里面的数据写到我们的接口提供的buffer里面

2. 我们缓存的结构体，首先是链表，有next，然后存储一个unit的单元，有data，还有offset，这里我们使用index
3. 现在我们的流程
- 首先在zvfs_read里面，我们不直接通过wait读取磁盘了，直接进入一个函数，然后函数里面实现先读缓存，然后再读io，更新缓存的操作
### 测试结果和优化
改完之后，我再次进行了fastdfs的download测试，但是发现性能提升微乎其微，然后我使用火焰图采集cpu使用
![alt text](images/image-11.png)
这里可以看到，我们的新的动态库确实走我们的缓存了，但是大部分还是没有命中，这个是为啥呢![alt text](images/image-12.png)
确实走我们的缓存的还是特别少

#### 优化方法
1. 这里有俩个思路，一个是减少我们的io，一个是增加我们的缓存命中率，减少io，我适当的增大了read_buffer的读空间
2. 这里我们是随机读我们之前upload上传的文件，但是我们的文件有大有小，当我们的缓存空间不够的时候，我们会轮转的淘汰，但是我们缓存一个大文件如果超空间了，我们就会把之前成百上千的小文件删掉，所以我们这里先通过限制文件的大小来实现增大我们的缓存命中率

### 优化后测试的结果，我们的性能超过了内核
![alt text](images/image-13.png)
这里可以看到，我们整个read的cpu占用都减少了



## 在优化完所有之后，我们重新测一下我们所有的性能
### zvfs
#### fio
![alt text](images/image-14.png)
#### rocksdb
fillseq.flush
![alt text](images/image-16.png)
randomread
![alt text](images/image-17.png)
#### fastdfs
![alt text](images/image-20.png)
![alt text](images/image-21.png)
#### mysql
![alt text](images/image-23.png)
### linux
#### fio
![alt text](images/image-15.png)
#### rocksdb
fillseq,flush
![alt text](images/image-18.png)
randomread
![alt text](images/image-19.png)
#### fastdfs
![alt text](images/image-22.png)
#### mysql
![alt text](images/image-24.png)


# 最后一个阶段，优化rocksdb的randomread的性能



## 首先来看这个我们的rocksdb的火焰图
### ![](images/image-25.png)
这里一开始看的时候，全是rocksdb的C++函数的调用，找了半天，终于找到了我们yqstore的读调用


### ![alt text](images/image-26.png)
最后再这里找到了，我们的read调用特别少

### 原因分析
我们的rocksdb的测试指令只存储了10w的key，但是我们的read一共读了2700w次，几乎每一个key都被我们缓存了，这里要测试我们的性能就需要增大我们的数据量，尽量让我们的缓存不能被命中，所以这里我更改了我们的rocksdb的测试指令，重新进行测试



# 更改我们的rocksdb的测试指令，重新测试



## 之前的指令
1. linux

- 写操作和flush落盘操作
```shell
LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench   --db=/tmp/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
```

- 随机读操作
```shell

LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench --db=/tmp/rocksdb-bench --benchmarks=readrandom --use_existing_db=1 --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
```

2. zvfs

- 写操作和flush落盘操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so /home/gyq2/src/rocksdb/db_bench   --db=/zvfs/rocksdb-bench --benchmarks=fillseq,flush   --num=100000 --threads=1 --compression_type=none --histogram=1 --sync=1
```

- 随机读操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so /home/gyq2/src/rocksdb/db_bench --db=/zvfs/rocksdb-bench --benchmarks=readrandom --use_existing_db=1   --num=100000 --duration=30 --threads=1 --compression_type=none --histogram=1
```

## 更新的指令及解读
1. linux

- 写操作和flush落盘操作
```shell
LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench \
  --db=/tmp/rocksdb \
  --benchmarks=fillseq,flush \
  --num=200000 --threads=1 --compression_type=none \
  --histogram=1 --disable_wal=0 --sync=1
```

- 随机读操作
```shell
LD_PRELOAD= /home/gyq2/src/rocksdb/db_bench \
  --db=/tmp/rocksdb \
  --benchmarks=readrandom --use_existing_db=1 \
  --num=200000 --duration=30 --threads=1 --compression_type=none \
  --histogram=1 --cache_size=0 --use_direct_reads=1
```

2. zvfs

- 写操作和flush落盘操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
  /home/gyq2/src/rocksdb/db_bench \
  --db=/zvfs/rocksdb \
  --benchmarks=fillseq,flush \
  --num=200000 --threads=1 --compression_type=none \
  --histogram=1 --disable_wal=0 --sync=1
```

- 随机读操作
```shell
LD_PRELOAD=/home/gyq2/spdk/examples/YQstore/bin/libstore.so \
  /home/gyq2/src/rocksdb/db_bench \
  --db=/zvfs/rocksdb \
  --benchmarks=readrandom --use_existing_db=1 \
  --num=200000 --duration=30 --threads=1 --compression_type=none \
  --histogram=1 --cache_size=0 --use_direct_reads=1
```

## 新指令和旧指令的区别
1. 我们再写指令里面把数据从10w条变成20w条
2. 把我们的缓存从默认的32MB改成0,然缓存不命中



## 测试结果
### zvfs
1. 写
![alt text](images/image-27.png)
2. 随机读
![alt text](images/image-32.png)


### linux
1. 写
![alt text](images/image-29.png)
2. 随机读
![alt text](images/image-31.png)


### 性能对比

|rocksdb|zvfs|linux|
|---|---|---|
|filseq,flush|4425ops/sec|1138ops/sec|
|randomread|9972ops/sec|3822 ops/sec|





# fio的读写测试数据
## zvfs
![alt text](images/fio-read-write-zvfs.png)
## linux
![alt text](images/fio-read-write-ext4.png)

## 对比
|fio|zvfs|linux|
|---|---|---|
|write|IOPS=11.1k|IOPS=4092|
|read|IOPS=11.8k|IOPS=4096|