.DEFAULT_GOAL := lib

SPDK_ROOT_DIR ?= $(abspath ../..)
ZVFS_CONFIG ?= config/zvfs.json

C_SRCS := src/zvfs.c src/shim.c src/inode.c tools/clear_all_inode.c

include $(SPDK_ROOT_DIR)/mk/spdk.common.mk

OBJS := $(addprefix build/,$(C_SRCS:.c=.o))
LIB_OBJS := $(filter build/src/%,$(OBJS))
TOOL_OBJ := build/tools/clear_all_inode.o

CFLAGS += $(ENV_CFLAGS) -Iinclude -DZVFS_CONFIG_PATH='"$(abspath $(ZVFS_CONFIG))"'
DPDK_LIB_LIST += rte_hash rte_rcu

SPDK_LIB_LIST = blob blob_bdev bdev_nvme event event_bdev

include $(SPDK_ROOT_DIR)/mk/spdk.app_vars.mk

LIBS += $(SPDK_LIB_LINKER_ARGS)
SYS_LIBS += -ldl

LDFLAGS += -Wl,-rpath,$(SPDK_ROOT_DIR)/build/lib
LDFLAGS += -Wl,-rpath,$(DPDK_LIB_DIR)

ifeq ($(TSAN),1)
CFLAGS += -O1 -g -fsanitize=thread
LDFLAGS += -fsanitize=thread
endif

.PHONY: lib tools libstore.so clear_all_inode clean
.DELETE_ON_ERROR:

lib libstore.so: bin/libstore.so

tools clear_all_inode: bin/clear_all_inode

bin/libstore.so: $(LIB_OBJS) $(SPDK_LIB_FILES) $(ENV_LIBS) Makefile | bin
	$(CC) -shared -Wl,-z,defs -o $@ $(CFLAGS) $(LDFLAGS) \
		$(LIB_OBJS) $(LIBS) $(ENV_LDFLAGS) $(SYS_LIBS)

bin/clear_all_inode: $(TOOL_OBJ) $(SPDK_LIB_FILES) $(ENV_LIBS) Makefile | bin
	$(CC) -o $@ $(CFLAGS) $(LDFLAGS) \
		$(TOOL_OBJ) $(LIBS) $(ENV_LDFLAGS) $(SYS_LIBS)

bin:
	mkdir -p $@

build/%.o: %.c build/%.d $(MAKEFILE_LIST)
	$(Q)mkdir -p $(@D)
	$(Q)echo "  CC $S/$@"
	$(Q)$(CC) -o $@ -MMD -MP -MF $(@:.o=.d.tmp) $(CFLAGS) -c $<
	$(Q)mv -f $(@:.o=.d.tmp) $(@:.o=.d)
	$(Q)touch -c $@

clean:
	rm -f $(OBJS) $(OBJS:.o=.d) $(OBJS:.o=.d.tmp) bin/libstore.so bin/clear_all_inode

include $(SPDK_ROOT_DIR)/mk/spdk.deps.mk
