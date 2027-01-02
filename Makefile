HOST_XU_ROOT ?= $(if $(wildcard ../xu/bin/xu),$(abspath ../xu),$(abspath ../../ripetap/xu))
HOST_XU_BIN := $(HOST_XU_ROOT)/bin/xu
HOST_XU_LINUX_BIN ?= $(HOST_XU_ROOT)/bin/platform/linux-x64/xu
HOST_XU_ARM64_BIN ?= $(HOST_XU_ROOT)/bin/platform/linux-arm64/xu
HOST_XU_STDLIB_ROOT := $(HOST_XU_ROOT)/src
ifeq ($(origin XU), undefined)
ifneq ($(wildcard $(HOST_XU_BIN)),)
export XU := $(HOST_XU_BIN)
export XU_ROOT := $(HOST_XU_ROOT)
export XU_STDLIB_ROOT := $(HOST_XU_ROOT)/src
export XUPATH := $(HOST_XU_ROOT)/src
else
XU := xu
endif
endif
CROSS_AS ?= x86_64-elf-as
CROSS_CC ?= x86_64-elf-gcc
CROSS_AR ?= x86_64-elf-ar
CROSS_LD ?= x86_64-elf-ld
CROSS_OBJCOPY ?= x86_64-elf-objcopy
AARCH64_CC ?= aarch64-linux-gnu-gcc
AARCH64_AR ?= aarch64-linux-gnu-ar
AARCH64_LD ?= aarch64-linux-gnu-ld
AARCH64_OBJCOPY ?= aarch64-linux-gnu-objcopy
LIBXUDF_CFLAGS := -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -mno-red-zone -mno-sse -mno-mmx -fPIE -fvisibility=hidden -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror -Ilibxudf/include
LIBXUDF_ARM64_CFLAGS := -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -fPIE -fvisibility=hidden -fno-tree-loop-distribute-patterns -mgeneral-regs-only -O2 -Wall -Wextra -Werror -Ilibxudf/include
RISCV64_LIBXUDF_CC ?= $(shell if [ -x /opt/homebrew/opt/llvm/bin/clang ]; then echo /opt/homebrew/opt/llvm/bin/clang; elif command -v riscv64-unknown-elf-gcc >/dev/null 2>&1; then echo riscv64-unknown-elf-gcc; fi)
RISCV64_LIBXUDF_AR ?= $(shell if [ -x /opt/homebrew/opt/llvm/bin/llvm-ar ]; then echo /opt/homebrew/opt/llvm/bin/llvm-ar; elif command -v riscv64-unknown-elf-ar >/dev/null 2>&1; then echo riscv64-unknown-elf-ar; else echo ar; fi)
LIBXUDF_RV64_TARGET_FLAGS := $(shell if echo "$(RISCV64_LIBXUDF_CC)" | grep -q clang; then echo "--target=riscv64-unknown-none-elf"; fi)
LIBXUDF_RV64_CFLAGS := $(LIBXUDF_RV64_TARGET_FLAGS) -march=rv64gc -mabi=lp64d -mcmodel=medany -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -fPIE -fvisibility=hidden -O2 -Wall -Wextra -Werror -Ilibxudf/include
QEMU ?= qemu-system-x86_64
PYTHON ?= python3

# 6-Layer Modular Architecture (arch / hal / drivers / xkernel+proc / surfaces+bridge / apps+shell)
KERNEL_ENTRY_SRCS  := main.xu
KERNEL_KCONFIG_SRCS := kconfig/diag_on.xu kconfig/diag_off.xu kconfig/profile_desktop.xu kconfig/profile_mobile.xu kconfig/profile_embedded.xu
KERNEL_SHARED_HAL_SRCS := hal/arch.xu hal/pci_dma.xu hal/pmm/pmm.xu
KERNEL_HAL_X64     := $(wildcard hal/x64/*.xu)
KERNEL_DRV_BUS     := drivers/bus/pci.xu drivers/bus/xhci.xu
KERNEL_DRV_BOARD   := drivers/board_x64/board_x64.xu
KERNEL_DRV_STORAGE := drivers/storage/blk.xu drivers/storage/nvme.xu drivers/storage/ahci.xu
KERNEL_DRV_DISPLAY := drivers/display/fb.xu drivers/display/vgpu.xu drivers/display/font.xu drivers/display/fb_console.xu
KERNEL_DRV_INPUT   := drivers/input/input.xu
KERNEL_DRV_NET     := drivers/net/virtio_net.xu drivers/net/e1000.xu drivers/net/vmxnet3.xu
KERNEL_DRV_SHARED  := drivers/virtio/transport.xu drivers/nvme/nvme.xu drivers/usb/hid.xu drivers/usb/xhci.xu drivers/usb/msc.xu drivers/usb/dbc.xu drivers/audio_hw/audio_hw.xu
KERNEL_DRV_AUDIO   := drivers/audio/audio.xu
KERNEL_DRV_ENTROPY := drivers/entropy/rng.xu
KERNEL_DRV_FS      := drivers/fs/v9p.xu
KERNEL_DRV_SRCS    := $(KERNEL_DRV_BUS) $(KERNEL_DRV_BOARD) $(KERNEL_DRV_STORAGE) $(KERNEL_DRV_DISPLAY) $(KERNEL_DRV_INPUT) $(KERNEL_DRV_AUDIO) $(KERNEL_DRV_ENTROPY) $(KERNEL_DRV_FS)
KERNEL_FS_SRCS     := fs/xufs_format.xu fs/xufs_vol.xu fs/xufs_alloc.xu fs/xufs_crypt.xu fs/xufs_btree.xu fs/xufs_cache.xu fs/xufs_fsck.xu fs/xufs.xu fs/installer.xu
KERNEL_NET_SRCS    := net/dhcp_dns.xu net/tls13.xu net/http_client.xu net/socket.xu
KERNEL_SHARED_DIAG_SRCS := fs/xufs_selftest.xu net/net_selftest.xu
KERNEL_XUCORE_SRCS := xucore/xucore_vfs.xu xucore/xucore_sys.xu xucore/xucore_drvhost.xu
KERNEL_PROC_SRCS   := proc/core_user.xu proc/sched.xu proc/ipc.xu proc/exec_vfs.xu proc/personality.xu proc/proc_ctx.xu proc/user_mm.xu proc/user_sock.xu proc/user_media_drm.xu proc/user_vfs_mm.xu proc/user_vfs_export.xu proc/user_signal_time.xu proc/foreign_drvhost.xu proc/user_syscall.xu proc/user_loader.xu proc/user_xapp.xu
KERNEL_BRIDGE_LINUX := bridge/linux/linux_drvhost.xu
KERNEL_BRIDGE_MAC  := bridge/macos/commpage.xu bridge/macos/mach.xu bridge/macos/kqueue.xu bridge/macos/gcd.xu bridge/macos/iokit.xu bridge/macos/apfs.xu bridge/macos/codesign.xu bridge/macos/sandbox.xu bridge/macos/launchd.xu bridge/macos/darwin_notify.xu bridge/macos/oslog.xu bridge/macos/macos_drvhost.xu
KERNEL_BRIDGE_WIN  := bridge/windows/nt_env.xu bridge/windows/win_bridge.xu bridge/windows/win_drvhost.xu
KERNEL_SHELL_CORE_SRCS := shell/shell.xu shell/hwprobe.xu
KERNEL_SHELL_DIAG_SRCS := shell/diag_cmds.xu shell/user_selftest.xu shell/user_selftest_waves.xu shell/user_selftest_sec_sysd.xu shell/sim_fixture.xu
KERNEL_SHELL_STUB_SRCS := shell/diag_stub.xu
SURFACE_PKG_SRCS   := surfaces/mod.xu surfaces/interaction.xu surfaces/widgets_contract.xu surfaces/perception_ring.xu surfaces/embedded_ui/mod.xu surfaces/mobile_ui/mod.xu surfaces/desktop_ui/mod.xu surfaces/server_ui/mod.xu
DRIVER_CORE_PKG_SRCS := drivers/mod.xu drivers/class_ops.xu drivers/devmgr.xu drivers/drvhost.xu drivers/power_match.xu drivers/iommu_msix.xu drivers/virtio_pci.xu drivers/z_limits_64.xu drivers/z_limits_32.xu drivers/sim/z_sim_hooks_off.xu
DRIVER_SIM_PKG_SRCS  := drivers/sim/dma_fence.xu drivers/sim/suspend_dirty.xu drivers/sim/qos_telemetry.xu drivers/sim/clk_ras.xu drivers/sim/pmu_opp.xu drivers/sim/pcie_sriov.xu drivers/sim/cxl_mem.xu drivers/sim/ufshci_mcq.xu drivers/sim/nvme_zns.xu drivers/sim/virtio_fs.xu drivers/sim/virtio_vsock.xu drivers/sim/virtio_iommu.xu drivers/sim/virtio_crypto.xu drivers/sim/virtio_mem.xu drivers/sim/virtio_pmem.xu drivers/sim/virtio_snd.xu drivers/sim/virtio_gpio.xu drivers/sim/virtio_i2c.xu drivers/sim/virtio_can.xu drivers/sim/virtio_spi.xu drivers/sim/virtio_rtc.xu drivers/sim/virtio_scmi.xu drivers/sim/z_sim_arena_dyn64.xu drivers/sim/z_sim_arena_static.xu drivers/sim/z_sim_hooks_on.xu
XKERNEL_CORE_PKG_SRCS := xkernel/error.xu xkernel/safe_raw.xu xkernel/owned.xu xkernel/handle.xu xkernel/channel.xu xkernel/waitset.xu xkernel/process.xu xkernel/service.xu xkernel/fence.xu xkernel/master_owner.xu xkernel/display.xu xkernel/net_master.xu xkernel/input_master.xu xkernel/audio_master.xu xkernel/crash.xu xkernel/task.xu xkernel/futex.xu xkernel/xuring.xu xkernel/io_step.xu xkernel/policy_kern.xu xkernel/pcc_gate.xu xkernel/exec_guard.xu xkernel/perm.xu xkernel/auth.xu xkernel/audit.xu xkernel/mpu.xu xkernel/xex.xu xkernel/xapp.xu xkernel/surface_policy.xu xkernel/syscall.xu xkernel/blkfs_cache.xu xkernel/blkfs_gpt.xu xkernel/blkfs_fat32.xu xkernel/blkfs_ext2.xu xkernel/vfs.xu xkernel/vnode.xu xkernel/z_pool_storage.xu xkernel/z_pool_storage_static.xu xkernel/z_pool_storage_dyn64.xu
XKERNEL_DIAG_PKG_SRCS := xkernel/selftest.xu xkernel/z_selftest_subsys.xu
KERNEL_CORE_PKG_SRCS := kmeta/mod.xu $(DRIVER_CORE_PKG_SRCS) $(XKERNEL_CORE_PKG_SRCS)
KERNEL_PKG_SRCS      := $(KERNEL_CORE_PKG_SRCS) $(DRIVER_SIM_PKG_SRCS) $(XKERNEL_DIAG_PKG_SRCS) $(SURFACE_PKG_SRCS)
KERNEL_SHARED_STACK_SRCS := $(KERNEL_KCONFIG_SRCS) $(KERNEL_SHARED_HAL_SRCS) $(KERNEL_DRV_NET) $(KERNEL_DRV_SHARED) $(KERNEL_FS_SRCS) $(KERNEL_NET_SRCS) $(KERNEL_XUCORE_SRCS)
KERNEL_X64_PKG_SRCS := $(KERNEL_HAL_X64) $(KERNEL_DRV_SRCS) $(KERNEL_PROC_SRCS) $(KERNEL_BRIDGE_LINUX) $(KERNEL_BRIDGE_MAC) $(KERNEL_BRIDGE_WIN) $(KERNEL_SHELL_CORE_SRCS)
KERNEL_MAIN_SRCS   := $(KERNEL_ENTRY_SRCS)
KERNEL_RELEASE_SRCS := $(KERNEL_ENTRY_SRCS)
XU_SRCS            := $(KERNEL_MAIN_SRCS) $(KERNEL_X64_PKG_SRCS) $(KERNEL_SHELL_DIAG_SRCS) $(KERNEL_SHARED_STACK_SRCS) $(KERNEL_SHARED_DIAG_SRCS) $(KERNEL_PKG_SRCS)
XU_RELEASE_SRCS    := $(KERNEL_RELEASE_SRCS) $(KERNEL_X64_PKG_SRCS) $(KERNEL_SHELL_STUB_SRCS) $(KERNEL_SHARED_STACK_SRCS) $(KERNEL_CORE_PKG_SRCS)
SYS_PKG_SRCS := $(wildcard sys/*.xu)
SYSD_PKG_SRCS := $(wildcard sysd/*.xu)
XDF_PKG_SRCS := $(wildcard xdf/*.xu)
COMPOSITOR_PKG_SRCS := $(wildcard compositor/*.xu)
XUNP_PKG_SRCS := $(wildcard xunp/*.xu)
PKG_PKG_SRCS := $(wildcard pkg/*.xu)
NETSTACK_PKG_SRCS := $(wildcard netstack/*.xu)
AUDIO_PKG_SRCS := $(wildcard audio/*.xu)
DESKTOP_SRCS := apps/desktop/main.xu apps/desktop/fb_xuos.xu apps/desktop/fb_host.xu apps/desktop/aqua_wm.xu apps/desktop/aqua_render_apps.xu apps/desktop/aqua_render_chrome.xu apps/desktop/aqua_ux.xu apps/desktop/aqua_actions.xu apps/desktop/aqua_input.xu apps/desktop/aqua_browser_launcher.xu apps/desktop/i18n.xu apps/desktop/xu.xun $(SYS_PKG_SRCS) $(XDF_PKG_SRCS) $(COMPOSITOR_PKG_SRCS) $(NETSTACK_PKG_SRCS)
DISPLAYD_SRCS := services/displayd/main.xu services/displayd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
HERALD_SRCS := services/herald/main.xu services/herald/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(COMPOSITOR_PKG_SRCS) $(XUNP_PKG_SRCS) $(PKG_PKG_SRCS) $(NETSTACK_PKG_SRCS) $(AUDIO_PKG_SRCS)
LIFECYCLED_SRCS := services/lifecycled/main.xu services/lifecycled/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS)
POWERD_SRCS := services/powerd/main.xu services/powerd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS)
PORTALD_SRCS := services/portald/main.xu services/portald/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS)
PKGD_SRCS := services/pkgd/main.xu services/pkgd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(PKG_PKG_SRCS)
XUNPD_SRCS := services/xunpd/main.xu services/xunpd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(XUNP_PKG_SRCS) $(NETSTACK_PKG_SRCS)
NETD_SRCS := services/netd/main.xu services/netd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(XUNP_PKG_SRCS) $(NETSTACK_PKG_SRCS)
AUDIOD_SRCS := services/audiod/main.xu services/audiod/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS) $(AUDIO_PKG_SRCS)
SECAGENTD_SRCS := services/secagentd/main.xu services/secagentd/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS)
KEYCHAIND_SRCS := services/keychaind/main.xu services/keychaind/xu.xun $(SYS_PKG_SRCS) $(SYSD_PKG_SRCS)
MOBILE_SHELL_SRCS := shells/mobile/main.xu shells/mobile/xu.xun $(SYS_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
EMBEDDED_HMI_SRCS := shells/embedded/main.xu shells/embedded/xu.xun $(SYS_PKG_SRCS) $(COMPOSITOR_PKG_SRCS) $(AUDIO_PKG_SRCS)
HORIZON_ROOT ?= $(abspath ../horizon)
WITH_HORIZON ?= $(if $(wildcard $(HORIZON_ROOT)/xu.xun),1,0)
BROWSER_DIR := $(HORIZON_ROOT)
ifeq ($(WITH_HORIZON),1)
BROWSER_SRCS := $(shell find $(BROWSER_DIR) -maxdepth 3 -name '*.xu' ! -path '$(BROWSER_DIR)/tests/*' ! -name '*_test.xu') $(BROWSER_DIR)/xu.xun $(SYS_PKG_SRCS)
BROWSER_MANIFEST := $(BROWSER_DIR)/manifest.xun
X64_HORIZON_DEPS := build/xubrowser.xex $(BROWSER_MANIFEST)
X64_HORIZON_DISK_ARGS := /apps/XuBrowser.xapp/manifest.xun=$(BROWSER_MANIFEST) /apps/XuBrowser.xapp/bin/main-x64.xex=build/xubrowser.xex $(if $(wildcard $(BROWSER_DIR)/assets/logo.png),/apps/XuBrowser.xapp/logo.png=$(BROWSER_DIR)/assets/logo.png)
ARM64_HORIZON_XEX := build/arm64/xubrowser_arm64.xex
ARM64_HORIZON_MANIFEST := $(BROWSER_MANIFEST)
ARM64_HORIZON_DISK_ARGS := /apps/XuBrowser.xapp/manifest.xun=$(BROWSER_MANIFEST) /apps/XuBrowser.xapp/bin/main-arm64.xex=build/arm64/xubrowser_arm64.xex $(if $(wildcard $(BROWSER_DIR)/assets/logo.png),/apps/XuBrowser.xapp/logo.png=$(BROWSER_DIR)/assets/logo.png)
else
BROWSER_SRCS :=
BROWSER_MANIFEST :=
X64_HORIZON_DEPS :=
X64_HORIZON_DISK_ARGS :=
ARM64_HORIZON_XEX :=
ARM64_HORIZON_MANIFEST :=
ARM64_HORIZON_DISK_ARGS :=
endif
FORGE_ROOT ?= $(abspath ../forge)
WITH_FORGE ?= $(if $(wildcard $(FORGE_ROOT)/xu.xun),1,0)
FORGE_DIR := $(FORGE_ROOT)
ifeq ($(WITH_FORGE),1)
FORGE_SRCS := $(shell find $(FORGE_DIR) -maxdepth 3 -name '*.xu' ! -path '$(FORGE_DIR)/tests/*' ! -name '*_test.xu') $(FORGE_DIR)/xu.xun
FORGE_MANIFEST := $(FORGE_DIR)/manifest.xun
X64_FORGE_DEPS := build/xuforge.xex $(FORGE_MANIFEST)
X64_FORGE_DISK_ARGS := /apps/XuForge.xapp/manifest.xun=$(FORGE_MANIFEST) /apps/XuForge.xapp/bin/main-x64.xex=build/xuforge.xex $(if $(wildcard $(FORGE_DIR)/assets/logo.png),/apps/XuForge.xapp/logo.png=$(FORGE_DIR)/assets/logo.png)
ARM64_FORGE_XEX := build/arm64/xuforge_arm64.xex
ARM64_FORGE_MANIFEST := $(FORGE_MANIFEST)
ARM64_FORGE_DISK_ARGS := /apps/XuForge.xapp/manifest.xun=$(FORGE_MANIFEST) /apps/XuForge.xapp/bin/main-arm64.xex=build/arm64/xuforge_arm64.xex $(if $(wildcard $(FORGE_DIR)/assets/logo.png),/apps/XuForge.xapp/logo.png=$(FORGE_DIR)/assets/logo.png)
RV64_FORGE_MANIFEST := $(FORGE_MANIFEST)
RV64_FORGE_DISK_ARGS := /apps/XuForge.xapp/manifest.xun=$(FORGE_MANIFEST) /apps/XuForge.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex $(if $(wildcard $(FORGE_DIR)/assets/logo.png),/apps/XuForge.xapp/logo.png=$(FORGE_DIR)/assets/logo.png)
else
FORGE_SRCS :=
FORGE_MANIFEST :=
X64_FORGE_DEPS :=
X64_FORGE_DISK_ARGS :=
ARM64_FORGE_XEX :=
ARM64_FORGE_MANIFEST :=
ARM64_FORGE_DISK_ARGS :=
RV64_FORGE_MANIFEST :=
RV64_FORGE_DISK_ARGS :=
endif
PROMPT_ROOT ?= $(abspath ../prompt)
WITH_PROMPT ?= $(if $(wildcard $(PROMPT_ROOT)/xu.xun),1,0)
PROMPT_DIR := $(PROMPT_ROOT)
ifeq ($(WITH_PROMPT),1)
PROMPT_SRCS := $(shell find $(PROMPT_DIR) -maxdepth 3 -name '*.xu' ! -path '$(PROMPT_DIR)/tests/*' ! -name '*_test.xu') $(PROMPT_DIR)/xu.xun
PROMPT_MANIFEST := $(PROMPT_DIR)/manifest.xun
X64_PROMPT_DEPS := build/xuprompt.xex $(PROMPT_MANIFEST)
X64_PROMPT_DISK_ARGS := /apps/XuPrompt.xapp/manifest.xun=$(PROMPT_MANIFEST) /apps/XuPrompt.xapp/bin/main-x64.xex=build/xuprompt.xex $(if $(wildcard $(PROMPT_DIR)/assets/logo.png),/apps/XuPrompt.xapp/logo.png=$(PROMPT_DIR)/assets/logo.png)
ARM64_PROMPT_XEX := build/arm64/xuprompt_arm64.xex
ARM64_PROMPT_MANIFEST := $(PROMPT_MANIFEST)
ARM64_PROMPT_DISK_ARGS := /apps/XuPrompt.xapp/manifest.xun=$(PROMPT_MANIFEST) /apps/XuPrompt.xapp/bin/main-arm64.xex=build/arm64/xuprompt_arm64.xex $(if $(wildcard $(PROMPT_DIR)/assets/logo.png),/apps/XuPrompt.xapp/logo.png=$(PROMPT_DIR)/assets/logo.png)
RV64_PROMPT_MANIFEST := $(PROMPT_MANIFEST)
RV64_PROMPT_DISK_ARGS := /apps/XuPrompt.xapp/manifest.xun=$(PROMPT_MANIFEST) /apps/XuPrompt.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex $(if $(wildcard $(PROMPT_DIR)/assets/logo.png),/apps/XuPrompt.xapp/logo.png=$(PROMPT_DIR)/assets/logo.png)
else
PROMPT_SRCS :=
PROMPT_MANIFEST :=
X64_PROMPT_DEPS :=
X64_PROMPT_DISK_ARGS :=
ARM64_PROMPT_XEX :=
ARM64_PROMPT_MANIFEST :=
ARM64_PROMPT_DISK_ARGS :=
RV64_PROMPT_MANIFEST :=
RV64_PROMPT_DISK_ARGS :=
endif
FOLIO_ROOT ?= $(abspath ../folio)
WITH_FOLIO ?= $(if $(wildcard $(FOLIO_ROOT)/xu.xun),1,0)
FOLIO_DIR := $(FOLIO_ROOT)
ifeq ($(WITH_FOLIO),1)
FOLIO_SRCS := $(shell find $(FOLIO_DIR) -maxdepth 3 -name '*.xu' ! -path '$(FOLIO_DIR)/tests/*' ! -name '*_test.xu') $(FOLIO_DIR)/xu.xun
FOLIO_MANIFEST := $(FOLIO_DIR)/manifest.xun
X64_FOLIO_DEPS := build/xufolio.xex $(FOLIO_MANIFEST)
X64_FOLIO_DISK_ARGS := /apps/XuFolio.xapp/manifest.xun=$(FOLIO_MANIFEST) /apps/XuFolio.xapp/bin/main-x64.xex=build/xufolio.xex $(if $(wildcard $(FOLIO_DIR)/assets/logo.png),/apps/XuFolio.xapp/logo.png=$(FOLIO_DIR)/assets/logo.png)
ARM64_FOLIO_XEX := build/arm64/xufolio_arm64.xex
ARM64_FOLIO_MANIFEST := $(FOLIO_MANIFEST)
ARM64_FOLIO_DISK_ARGS := /apps/XuFolio.xapp/manifest.xun=$(FOLIO_MANIFEST) /apps/XuFolio.xapp/bin/main-arm64.xex=build/arm64/xufolio_arm64.xex $(if $(wildcard $(FOLIO_DIR)/assets/logo.png),/apps/XuFolio.xapp/logo.png=$(FOLIO_DIR)/assets/logo.png)
RV64_FOLIO_MANIFEST := $(FOLIO_MANIFEST)
RV64_FOLIO_DISK_ARGS := /apps/XuFolio.xapp/manifest.xun=$(FOLIO_MANIFEST) /apps/XuFolio.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex $(if $(wildcard $(FOLIO_DIR)/assets/logo.png),/apps/XuFolio.xapp/logo.png=$(FOLIO_DIR)/assets/logo.png)
else
FOLIO_SRCS :=
FOLIO_MANIFEST :=
X64_FOLIO_DEPS :=
X64_FOLIO_DISK_ARGS :=
ARM64_FOLIO_XEX :=
ARM64_FOLIO_MANIFEST :=
ARM64_FOLIO_DISK_ARGS :=
RV64_FOLIO_MANIFEST :=
RV64_FOLIO_DISK_ARGS :=
endif
XU_ASSETS_ROOT ?= $(if $(wildcard ../assets),$(abspath ../assets),$(abspath ../xu-assets))
WITH_ASSETS ?= $(if $(and $(wildcard $(XU_ASSETS_ROOT)/xu.xun),$(wildcard $(XU_ASSETS_ROOT)/xapp.xun)),1,0)
ASSETS_APP_DIR := $(XU_ASSETS_ROOT)
ifeq ($(WITH_ASSETS),1)
ASSETS_APP_SRCS := $(shell find $(ASSETS_APP_DIR) -maxdepth 3 -name '*.xu' ! -path '$(ASSETS_APP_DIR)/tests/*' ! -name '*_test.xu') $(ASSETS_APP_DIR)/xu.xun
ASSETS_APP_MANIFEST := $(ASSETS_APP_DIR)/xapp.xun
X64_ASSETS_DEPS := build/xuassets.xex $(ASSETS_APP_MANIFEST)
X64_ASSETS_DISK_ARGS := /apps/XuAssets.xapp/manifest.xun=$(ASSETS_APP_MANIFEST) /apps/XuAssets.xapp/bin/main-x64.xex=build/xuassets.xex $(if $(wildcard $(ASSETS_APP_DIR)/assets/logo.png),/apps/XuAssets.xapp/logo.png=$(ASSETS_APP_DIR)/assets/logo.png)
ARM64_ASSETS_XEX := build/arm64/xuassets_arm64.xex
ARM64_ASSETS_MANIFEST := $(ASSETS_APP_MANIFEST)
ARM64_ASSETS_DISK_ARGS := /apps/XuAssets.xapp/manifest.xun=$(ASSETS_APP_MANIFEST) /apps/XuAssets.xapp/bin/main-arm64.xex=build/arm64/xuassets_arm64.xex $(if $(wildcard $(ASSETS_APP_DIR)/assets/logo.png),/apps/XuAssets.xapp/logo.png=$(ASSETS_APP_DIR)/assets/logo.png)
RV64_ASSETS_MANIFEST := $(ASSETS_APP_MANIFEST)
RV64_ASSETS_DISK_ARGS := /apps/XuAssets.xapp/manifest.xun=$(ASSETS_APP_MANIFEST) /apps/XuAssets.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex $(if $(wildcard $(ASSETS_APP_DIR)/assets/logo.png),/apps/XuAssets.xapp/logo.png=$(ASSETS_APP_DIR)/assets/logo.png)
else
ASSETS_APP_SRCS :=
ASSETS_APP_MANIFEST :=
X64_ASSETS_DEPS :=
X64_ASSETS_DISK_ARGS :=
ARM64_ASSETS_XEX :=
ARM64_ASSETS_MANIFEST :=
ARM64_ASSETS_DISK_ARGS :=
RV64_ASSETS_MANIFEST :=
RV64_ASSETS_DISK_ARGS :=
endif
XU_ASSETS_FONT_DIR := $(if $(wildcard $(XU_ASSETS_ROOT)/fonts/font.ttf),$(XU_ASSETS_ROOT)/fonts,assets)
XU_ASSETS_PACK_MANIFEST := $(if $(wildcard $(XU_ASSETS_ROOT)/manifest.xun),$(XU_ASSETS_ROOT)/manifest.xun,)
XU_ASSETS_SYS_XUN := $(if $(wildcard $(XU_ASSETS_ROOT)/defaults/system.xun),$(XU_ASSETS_ROOT)/defaults/system.xun,)
XU_ASSETS_STORE_XUN := $(if $(wildcard $(XU_ASSETS_ROOT)/defaults/store.xun),$(XU_ASSETS_ROOT)/defaults/store.xun,)
XU_ASSETS_CAT_XUN := $(if $(wildcard $(XU_ASSETS_ROOT)/defaults/store_catalog.xun),$(XU_ASSETS_ROOT)/defaults/store_catalog.xun,)
XU_ASSETS_WINCTRL_CONF := $(if $(wildcard $(XU_ASSETS_ROOT)/defaults/window_controls.conf),$(XU_ASSETS_ROOT)/defaults/window_controls.conf,)
XU_ASSETS_LOGO_PNG := $(if $(wildcard $(XU_ASSETS_ROOT)/brand/logo.png),$(XU_ASSETS_ROOT)/brand/logo.png,)
XU_ASSETS_QR_PNG := $(if $(wildcard $(XU_ASSETS_ROOT)/brand/sponsor_qr.png),$(XU_ASSETS_ROOT)/brand/sponsor_qr.png,)
XU_ASSETS_FONT_LIC := $(if $(wildcard $(XU_ASSETS_ROOT)/fonts/FONT_LICENSE.txt),$(XU_ASSETS_ROOT)/fonts/FONT_LICENSE.txt,)
XU_ASSETS_SKIN_AURORA := $(if $(wildcard $(XU_ASSETS_ROOT)/skins/aurora-grid.skin.xun),$(XU_ASSETS_ROOT)/skins/aurora-grid.skin.xun,)
XU_ASSETS_SKIN_AMBER := $(if $(wildcard $(XU_ASSETS_ROOT)/skins/cyber-amber.skin.xun),$(XU_ASSETS_ROOT)/skins/cyber-amber.skin.xun,)
XU_ASSETS_SKIN_SAKURA := $(if $(wildcard $(XU_ASSETS_ROOT)/skins/sakura-glass.skin.xun),$(XU_ASSETS_ROOT)/skins/sakura-glass.skin.xun,)
XU_ASSETS_GBK_BIN := $(if $(wildcard $(XU_ASSETS_ROOT)/tables/gbk_u16.bin),$(XU_ASSETS_ROOT)/tables/gbk_u16.bin,)
XU_ASSETS_DEPS := $(XU_ASSETS_FONT_DIR)/font.ttf $(XU_ASSETS_FONT_DIR)/mono.ttf $(XU_ASSETS_FONT_DIR)/cjk.ttf $(XU_ASSETS_FONT_DIR)/icons.ttf $(XU_ASSETS_PACK_MANIFEST) $(XU_ASSETS_SYS_XUN) $(XU_ASSETS_STORE_XUN) $(XU_ASSETS_CAT_XUN) $(XU_ASSETS_WINCTRL_CONF) $(XU_ASSETS_LOGO_PNG) $(XU_ASSETS_QR_PNG) $(XU_ASSETS_FONT_LIC) $(XU_ASSETS_SKIN_AURORA) $(XU_ASSETS_SKIN_AMBER) $(XU_ASSETS_SKIN_SAKURA) $(XU_ASSETS_GBK_BIN)
XU_ASSETS_DISK_ARGS := /etc/font.ttf=$(XU_ASSETS_FONT_DIR)/font.ttf /etc/mono.ttf=$(XU_ASSETS_FONT_DIR)/mono.ttf /etc/cjk.ttf=$(XU_ASSETS_FONT_DIR)/cjk.ttf /etc/icons.ttf=$(XU_ASSETS_FONT_DIR)/icons.ttf /etc/fonts/font.ttf=$(XU_ASSETS_FONT_DIR)/font.ttf /etc/fonts/mono.ttf=$(XU_ASSETS_FONT_DIR)/mono.ttf /etc/fonts/cjk.ttf=$(XU_ASSETS_FONT_DIR)/cjk.ttf /etc/fonts/icons.ttf=$(XU_ASSETS_FONT_DIR)/icons.ttf $(if $(XU_ASSETS_FONT_LIC),/etc/fonts/FONT_LICENSE.txt=$(XU_ASSETS_FONT_LIC)) $(if $(XU_ASSETS_PACK_MANIFEST),/etc/manifest.xun=$(XU_ASSETS_PACK_MANIFEST)) $(if $(XU_ASSETS_LOGO_PNG),/etc/brand/logo.png=$(XU_ASSETS_LOGO_PNG)) $(if $(XU_ASSETS_QR_PNG),/etc/brand/sponsor_qr.png=$(XU_ASSETS_QR_PNG) /etc/xu/sponsor_qr.png=$(XU_ASSETS_QR_PNG)) $(if $(XU_ASSETS_SYS_XUN),/etc/defaults/system.xun=$(XU_ASSETS_SYS_XUN) /etc/xu/system.xun=$(XU_ASSETS_SYS_XUN)) $(if $(XU_ASSETS_STORE_XUN),/etc/defaults/store.xun=$(XU_ASSETS_STORE_XUN) /etc/xu/store.xun=$(XU_ASSETS_STORE_XUN)) $(if $(XU_ASSETS_CAT_XUN),/etc/defaults/store_catalog.xun=$(XU_ASSETS_CAT_XUN) /etc/xu/store_catalog.xun=$(XU_ASSETS_CAT_XUN)) $(if $(XU_ASSETS_WINCTRL_CONF),/etc/defaults/window_controls.conf=$(XU_ASSETS_WINCTRL_CONF)) $(if $(XU_ASSETS_SKIN_AURORA),/etc/skins/aurora-grid.skin.xun=$(XU_ASSETS_SKIN_AURORA)) $(if $(XU_ASSETS_SKIN_AMBER),/etc/skins/cyber-amber.skin.xun=$(XU_ASSETS_SKIN_AMBER)) $(if $(XU_ASSETS_SKIN_SAKURA),/etc/skins/sakura-glass.skin.xun=$(XU_ASSETS_SKIN_SAKURA)) $(if $(XU_ASSETS_GBK_BIN),/etc/tables/gbk_u16.bin=$(XU_ASSETS_GBK_BIN))
WITH_XU ?= $(if $(and $(wildcard $(HOST_XU_ARM64_BIN)),$(wildcard $(HOST_XU_LINUX_BIN)),$(wildcard $(HOST_XU_STDLIB_ROOT)/runtime/core/core.xu)),1,0)
ifeq ($(WITH_XU),1)
ARM64_XU_DEPS := $(HOST_XU_ARM64_BIN) $(HOST_XU_STDLIB_ROOT)/runtime/core/core.xu
ARM64_XU_DISK_ARGS := /bin/xu=$(HOST_XU_ARM64_BIN) --xu-stdlib $(HOST_XU_STDLIB_ROOT)
X64_XU_DEPS := $(HOST_XU_LINUX_BIN) $(HOST_XU_STDLIB_ROOT)/runtime/core/core.xu
X64_XU_DISK_ARGS := /bin/xu=$(HOST_XU_LINUX_BIN) --xu-stdlib $(HOST_XU_STDLIB_ROOT)
X64_EXTRA_DESKTOP_DEPS :=
X64_EXTRA_DESKTOP_ARGS :=
else
ARM64_XU_DEPS :=
ARM64_XU_DISK_ARGS :=
X64_XU_DEPS :=
X64_XU_DISK_ARGS :=
X64_EXTRA_DESKTOP_DEPS := build/desktop_linux build/desktop_macos
X64_EXTRA_DESKTOP_ARGS := /bin/desktop_linux=build/desktop_linux /bin/desktop_macos=build/desktop_macos
endif
SCOPE_SRCS := apps/scope/main.xu apps/scope/i18n.xu apps/scope/xu.xun $(SYS_PKG_SRCS) $(XDF_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
ATELIER_SRCS := apps/atelier/main.xu apps/atelier/i18n.xu apps/atelier/xu.xun $(SYS_PKG_SRCS) $(XDF_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
HALLMARK_SRCS := apps/hallmark/main.xu apps/hallmark/i18n.xu apps/hallmark/sponsor.xu apps/hallmark/xu.xun $(SYS_PKG_SRCS) $(XDF_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
INSTALLER_SRCS := apps/installer/main.xu apps/installer/xu.xun $(SYS_PKG_SRCS) $(XDF_PKG_SRCS) $(COMPOSITOR_PKG_SRCS)
XUDF_PKG_SRCS := $(wildcard xudf/*.xu)
DRV_RNG_XU_SRCS := apps/drv_rng_xu/main.xu $(XUDF_PKG_SRCS)
CPU_FLAGS := max
HOST_SIGNER_BIN := build/host_signer/xuos_sign_bin
XEX_BUILD_FLAGS ?= --size-aggressive --strip

.PHONY: all qemu gui gui-console verify clean check debug release verify-release libxudf iso iso-arm64 usb verify-initrd verify-installer

all: build/os.elf build/disk.img build/nvme.img build/sata.img build/libxudf.a

libxudf: build/libxudf.a build/drvhost_c.elf build/virtio_rng_drv.elf build/virtio_drvhost.elf build/arm64/libxudf_arm64.a build/arm64/virtio_drvhost_arm64.elf $(if $(RISCV64_LIBXUDF_CC),build/riscv64/libxudf_riscv64.a)

release: build/os_release.elf

debug: build/os64_dbg.elf

build/kernel_xu_dbg.o: $(XU_SRCS) xu.xun | build
	$(XU) build --profile=freestanding --target=x64-none --no-sse -g --emit-obj $(KERNEL_MAIN_SRCS) -o build/kernel_xu_dbg.o

build/os64_dbg.elf: build/boot.o build/kernel_xu_dbg.o arch/x86_64/linker.ld
	$(CROSS_LD) -T arch/x86_64/linker.ld -z max-page-size=0x1000 -nostdlib build/boot.o build/kernel_xu_dbg.o -o build/os64_dbg.elf

build:
	mkdir -p build

$(HOST_SIGNER_BIN): scripts/xuos_sign.py | build
	$(PYTHON) scripts/xuos_sign.py export-pubkeys >/dev/null
	@touch $@

build/hostshare/hello_host.txt: build/hostshare/bin/xu | build
	mkdir -p build/hostshare/bin build/hostshare/cache build/hostshare/tmp
	printf 'XUOS-9P2000L-HOST-SEED!\n' > build/hostshare/hello_host.txt

build/hostshare/bin/xu: $(HOST_XU_LINUX_BIN) | build
	mkdir -p build/hostshare/bin build/hostshare/cache build/hostshare/tmp
	cp -f "$(HOST_XU_LINUX_BIN)" build/hostshare/bin/xu && chmod 755 build/hostshare/bin/xu
	@if [ -d "$(HOST_XU_ROOT)/src" ]; then \
		rsync -a --delete "$(HOST_XU_ROOT)/src/" build/hostshare/src/; \
	fi

build/kernel_xu.o: $(XU_SRCS) xu.xun | build
	XU_SYMMAP=build/kernel_xu.symmap $(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --no-sse --emit-obj $(KERNEL_MAIN_SRCS) -o build/kernel_xu.o

build/user_hello.o: userprog/hello.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj userprog/hello.xu -o build/user_hello.o

build/hello.elf: build/user_hello.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_hello.o -o build/hello.elf

build/user_fault.o: userprog/fault.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj userprog/fault.xu -o build/user_fault.o

build/fault.elf: build/user_fault.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_fault.o -o build/fault.elf

build/user_vfs_ipc.o: userprog/vfs_ipc.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj userprog/vfs_ipc.xu -o build/user_vfs_ipc.o

build/vfs_ipc.elf: build/user_vfs_ipc.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_vfs_ipc.o -o build/vfs_ipc.elf

build/user_darwin_xnu.o: userprog/darwin_xnu.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj userprog/darwin_xnu.xu -o build/user_darwin_xnu.o

build/darwin_xnu.elf: build/user_darwin_xnu.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_darwin_xnu.o -o build/darwin_xnu.elf

build/libxudf_x64.o: libxudf/src/xudf_x64.c libxudf/include/xudf.h | build
	$(CROSS_CC) $(LIBXUDF_CFLAGS) -c $< -o $@

build/libxudf.a: build/libxudf_x64.o
	rm -f $@
	$(CROSS_AR) rcs $@ $^

build/drvhost_c.o: libxudf/examples/drvhost_c.c libxudf/include/xudf.h | build
	$(CROSS_CC) $(LIBXUDF_CFLAGS) -c $< -o $@

build/drvhost_c.elf: build/drvhost_c.o build/libxudf.a userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/drvhost_c.o build/libxudf.a -o $@

build/virtio_rng_drv.o: libxudf/examples/virtio_rng_drvhost.c libxudf/include/xudf.h | build
	$(CROSS_CC) $(LIBXUDF_CFLAGS) -c $< -o $@

build/virtio_rng_drv.elf: build/virtio_rng_drv.o build/libxudf.a userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/virtio_rng_drv.o build/libxudf.a -o $@

build/virtio_drvhost.o: libxudf/examples/virtio_multi_drvhost.c libxudf/include/xudf.h | build
	$(CROSS_CC) $(LIBXUDF_CFLAGS) -c $< -o $@

build/virtio_drvhost.elf: build/virtio_drvhost.o build/libxudf.a userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/virtio_drvhost.o build/libxudf.a -o $@

build/arm64/libxudf_arm64.o: libxudf/src/xudf_arm64.c libxudf/include/xudf.h | build/arm64
	$(AARCH64_CC) $(LIBXUDF_ARM64_CFLAGS) -c $< -o $@

build/arm64/libxudf_arm64.a: build/arm64/libxudf_arm64.o
	rm -f $@
	$(AARCH64_AR) rcs $@ $^

build/arm64/virtio_drvhost_arm64.o: libxudf/examples/virtio_arm64_drvhost.c libxudf/include/xudf.h | build/arm64
	$(AARCH64_CC) $(LIBXUDF_ARM64_CFLAGS) -c $< -o $@

build/arm64/virtio_drvhost_arm64.elf: build/arm64/virtio_drvhost_arm64.o build/arm64/libxudf_arm64.a userprog/linker.ld
	$(AARCH64_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/arm64/virtio_drvhost_arm64.o build/arm64/libxudf_arm64.a -o $@

build/riscv64/libxudf_riscv64.o: libxudf/src/xudf_riscv64.c libxudf/include/xudf.h
	@mkdir -p build/riscv64
	$(RISCV64_LIBXUDF_CC) $(LIBXUDF_RV64_CFLAGS) -c $< -o $@

build/riscv64/libxudf_riscv64.a: build/riscv64/libxudf_riscv64.o
	rm -f $@
	$(RISCV64_LIBXUDF_AR) rcs $@ $^

build/user_xucore_native.o: apps/native/main.xu apps/native/sys_x64.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj apps/native/main.xu apps/native/sys_x64.xu -o build/user_xucore_native.o

build/xucore_native.elf: build/user_xucore_native.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_xucore_native.o -o build/xucore_native.elf

build/user_proccap.o: userprog/proccap.xu apps/native/sys_x64.xu | build
	$(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --emit-obj userprog/proccap.xu apps/native/sys_x64.xu -o build/user_proccap.o

build/proccap.elf: build/user_proccap.o userprog/linker.ld
	$(CROSS_LD) -T userprog/linker.ld -z max-page-size=0x1000 -nostdlib build/user_proccap.o -o build/proccap.elf

build/xucore_native.xex: apps/native/main.xu apps/native/sys_x64.xu scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) apps/native/main.xu apps/native/sys_x64.xu -o build/xucore_native.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@
	$(PYTHON) scripts/xuos_sign.py gen-pkg-fixtures $@ bin/main-x64.xex $@.pkgfix

build/xudrv_rng.xex: $(DRV_RNG_XU_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(DRV_RNG_XU_SRCS) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xudrv_rng.xex: $(DRV_RNG_XU_SRCS) scripts/xuos_sign.py | build/arm64 $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(DRV_RNG_XU_SRCS) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

HOSTED_APP_SRCS := apps/hosted/main.xu apps/hosted/suites_v09_v26.xu apps/hosted/suites_v27_v44.xu apps/hosted/suites_v45_v57.xu

build/xuos_hosted_app.xex: $(HOSTED_APP_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(HOSTED_APP_SRCS) -o build/xuos_hosted_app.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/linux_app: userprog/guest_cli.xu | build
	$(XU) build --target=linux-x64 userprog/guest_cli.xu -o build/linux_app

build/macos_app: userprog/guest_cli.xu | build
	$(XU) build --target=macos-x64 userprog/guest_cli.xu -o build/macos_app

build/windows_app.exe: userprog/guest_cli.xu | build
	$(XU) build --target=windows-x64 userprog/guest_cli.xu -o build/windows_app.exe

build/xucocoa_entry.o: userprog/xucocoa_entry.S | build
	$(CROSS_AS) --64 userprog/xucocoa_entry.S -o build/xucocoa_entry.o

build/xucocoa_rt.o: userprog/xucocoa_rt.c userprog/xurt_font8x8.h userprog/xurt_math.h userprog/xurt_alloc.h | build
	$(CROSS_CC) -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -fPIE -fvisibility=hidden -msse2 -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror -c userprog/xucocoa_rt.c -o build/xucocoa_rt.o

build/libxucocoa.elf: build/xucocoa_entry.o build/xucocoa_rt.o userprog/xucocoa_rt.ld
	$(CROSS_LD) -T userprog/xucocoa_rt.ld -z max-page-size=0x1000 -nostdlib build/xucocoa_entry.o build/xucocoa_rt.o -o build/libxucocoa.elf

build/xuwin32_entry.o: userprog/xuwin32_entry.S | build
	$(CROSS_AS) --64 userprog/xuwin32_entry.S -o build/xuwin32_entry.o

build/xuwin32_rt.o: userprog/xuwin32_rt.c userprog/xurt_font8x8.h userprog/xurt_math.h userprog/xurt_alloc.h userprog/xuwin32_crt.h | build
	$(CROSS_CC) -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -fPIE -fvisibility=hidden -msse2 -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror -c userprog/xuwin32_rt.c -o build/xuwin32_rt.o

build/libxuwin32.elf: build/xuwin32_entry.o build/xuwin32_rt.o userprog/xucocoa_rt.ld
	$(CROSS_LD) -T userprog/xucocoa_rt.ld -z max-page-size=0x1000 -nostdlib build/xuwin32_entry.o build/xuwin32_rt.o -o build/libxuwin32.elf

HOST_OS := $(shell uname -s)
MINGW_CC := $(shell command -v x86_64-w64-mingw32-gcc 2>/dev/null)

build/cocoa_demo_macos: userprog/cocoa_demo.m scripts/gen_cocoa_demo_macho.py | build
ifeq ($(HOST_OS),Darwin)
	clang -arch x86_64 -O2 -framework Cocoa userprog/cocoa_demo.m -o build/cocoa_demo_macos
else
	$(PYTHON) scripts/gen_cocoa_demo_macho.py build/cocoa_demo_macos
endif

build/win32_gui_demo.exe: userprog/win32_gui_demo.c scripts/gen_win32_gui_demo_pe.py | build
ifneq ($(MINGW_CC),)
	$(MINGW_CC) -O2 -nostdlib -e WinMainCRTStartup userprog/win32_gui_demo.c -lkernel32 -luser32 -lgdi32 -o build/win32_gui_demo.exe
else
	$(PYTHON) scripts/gen_win32_gui_demo_pe.py build/win32_gui_demo.exe
endif

build/desktop_linux: $(DESKTOP_SRCS) | build
	$(XU) build --target=linux-x64 apps/desktop -o build/desktop_linux

build/desktop_macos: $(DESKTOP_SRCS) | build
	$(XU) build --target=macos-x64 apps/desktop -o build/desktop_macos

XEX_SPECS := \
	xudesktop:DESKTOP_SRCS:apps/desktop \
	xuscope:SCOPE_SRCS:apps/scope \
	xuatelier:ATELIER_SRCS:apps/atelier \
	xuhallmark:HALLMARK_SRCS:apps/hallmark \
	xuinstaller:INSTALLER_SRCS:apps/installer \
	xudisplayd:DISPLAYD_SRCS:services/displayd \
	xumobile:MOBILE_SHELL_SRCS:shells/mobile \
	xuembedded:EMBEDDED_HMI_SRCS:shells/embedded \
	xuherald:HERALD_SRCS:services/herald \
	xulifecycled:LIFECYCLED_SRCS:services/lifecycled \
	xupowerd:POWERD_SRCS:services/powerd \
	xuportald:PORTALD_SRCS:services/portald \
	xuxunpd:XUNPD_SRCS:services/xunpd \
	xupkgd:PKGD_SRCS:services/pkgd \
	xunetd:NETD_SRCS:services/netd \
	xuaudiod:AUDIOD_SRCS:services/audiod \
	xusecagentd:SECAGENTD_SRCS:services/secagentd \
	xukeychaind:KEYCHAIND_SRCS:services/keychaind

define X64_XEX_RULE
build/$(1).xex: $$($(2)) scripts/xuos_sign.py | build $$(wildcard $$(XU)) $$(HOST_SIGNER_BIN)
	$$(XU) build --target=xuos-x64 $$(XEX_BUILD_FLAGS) $(3) -o $$@
	$$(PYTHON) scripts/xuos_sign.py sign-xex $$@
endef

define ARM64_XEX_RULE
build/arm64/$(1)_arm64.xex: $$($(2)) scripts/xuos_sign.py | build/arm64 $$(wildcard $$(XU)) $$(HOST_SIGNER_BIN)
	$$(XU) build --target=xuos-arm64 $$(XEX_BUILD_FLAGS) $(3) -o $$@
	$$(PYTHON) scripts/xuos_sign.py sign-xex $$@
endef

$(foreach s,$(XEX_SPECS),$(eval $(call X64_XEX_RULE,$(word 1,$(subst :, ,$(s))),$(word 2,$(subst :, ,$(s))),$(word 3,$(subst :, ,$(s))))))

build/xubrowser.xex: $(BROWSER_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	@test -f "$(BROWSER_DIR)/xu.xun" || (echo "Missing Horizon repo at $(BROWSER_DIR); set HORIZON_ROOT=..." && exit 1)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(BROWSER_DIR) -o build/xubrowser.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/xuforge.xex: $(FORGE_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	@test -f "$(FORGE_DIR)/xu.xun" || (echo "Missing Forge repo at $(FORGE_DIR); set FORGE_ROOT=..." && exit 1)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(FORGE_DIR) -o build/xuforge.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/xuprompt.xex: $(PROMPT_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	@test -f "$(PROMPT_DIR)/xu.xun" || (echo "Missing Prompt repo at $(PROMPT_DIR); set PROMPT_ROOT=..." && exit 1)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(PROMPT_DIR) -o build/xuprompt.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/xufolio.xex: $(FOLIO_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	@test -f "$(FOLIO_DIR)/xu.xun" || (echo "Missing Folio repo at $(FOLIO_DIR); set FOLIO_ROOT=..." && exit 1)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(FOLIO_DIR) -o build/xufolio.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/xuassets.xex: $(ASSETS_APP_SRCS) scripts/xuos_sign.py | build $(HOST_SIGNER_BIN)
	@test -f "$(ASSETS_APP_DIR)/xu.xun" || (echo "Missing Assets repo at $(ASSETS_APP_DIR); set XU_ASSETS_ROOT=..." && exit 1)
	$(XU) build --target=xuos-x64 $(XEX_BUILD_FLAGS) $(ASSETS_APP_DIR) -o build/xuassets.xex
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/boot.o: arch/x86_64/boot.S | build
	$(CROSS_AS) --64 arch/x86_64/boot.S -o build/boot.o

build/os64.elf: build/boot.o build/kernel_xu.o arch/x86_64/linker.ld
	$(CROSS_LD) -T arch/x86_64/linker.ld -z max-page-size=0x1000 -nostdlib build/boot.o build/kernel_xu.o -o build/os64.elf

build/os.elf: build/os64.elf
	$(CROSS_OBJCOPY) -O elf32-i386 build/os64.elf build/os.elf

build/kernel_xu_release.o: $(XU_RELEASE_SRCS) xu.xun | build
	XU_SYMMAP=build/kernel_xu_release.symmap $(XU) build --profile=freestanding --target=x64-none --chip=x86-64-generic --no-sse --cfg=release --emit-obj $(KERNEL_RELEASE_SRCS) -o build/kernel_xu_release.o

build/os64_release.elf: build/boot.o build/kernel_xu_release.o arch/x86_64/linker.ld
	$(CROSS_LD) -T arch/x86_64/linker.ld -z max-page-size=0x1000 -nostdlib build/boot.o build/kernel_xu_release.o -o build/os64_release.elf

build/os_release.elf: build/os64_release.elf
	$(CROSS_OBJCOPY) --strip-unneeded -O elf32-i386 build/os64_release.elf build/os_release.elf

build/disk.img: build/xudrv_rng.xex apps/drv_rng_xu/manifest.xun build/hello.elf build/fault.elf build/vfs_ipc.elf build/darwin_xnu.elf build/drvhost_c.elf build/virtio_rng_drv.elf build/virtio_drvhost.elf build/xucore_native.elf build/proccap.elf build/xucore_native.xex build/xuos_hosted_app.xex $(X64_HORIZON_DEPS) $(X64_FORGE_DEPS) $(X64_PROMPT_DEPS) $(X64_FOLIO_DEPS) $(X64_ASSETS_DEPS) $(X64_XU_DEPS) build/xuscope.xex build/xuatelier.xex build/xuhallmark.xex build/xuinstaller.xex build/xudesktop.xex build/xudisplayd.xex build/xuherald.xex build/xulifecycled.xex build/xupowerd.xex build/xuportald.xex build/xuxunpd.xex build/xupkgd.xex build/xunetd.xex build/xuaudiod.xex build/xusecagentd.xex build/xukeychaind.xex build/xumobile.xex build/xuembedded.xex apps/native/manifest.xun apps/hosted/manifest.xun apps/scope/manifest.xun apps/atelier/manifest.xun apps/hallmark/manifest.xun apps/installer/manifest.xun apps/desktop/manifest.xun services/displayd/manifest.xun services/herald/manifest.xun services/lifecycled/manifest.xun services/powerd/manifest.xun services/portald/manifest.xun services/xunpd/manifest.xun services/pkgd/manifest.xun services/netd/manifest.xun services/audiod/manifest.xun services/secagentd/manifest.xun services/keychaind/manifest.xun shells/mobile/manifest.xun shells/embedded/manifest.xun build/linux_app build/macos_app build/windows_app.exe build/libxucocoa.elf build/libxuwin32.elf build/cocoa_demo_macos build/win32_gui_demo.exe $(X64_EXTRA_DESKTOP_DEPS) $(XU_ASSETS_DEPS) scripts/mkdisk.py | build
	$(PYTHON) scripts/mkdisk.py build/disk.img \
		/bin/hello.elf=build/hello.elf \
		/bin/fault.elf=build/fault.elf \
		/bin/vfs_ipc.elf=build/vfs_ipc.elf \
		/bin/darwin_xnu.elf=build/darwin_xnu.elf \
		/bin/drvhost_c.elf=build/drvhost_c.elf \
		/bin/virtio_rng_drv.elf=build/virtio_rng_drv.elf \
		/bin/xudrv_rng.xex=build/xudrv_rng.xex \
		/apps/XuDrvRng.xapp/manifest.xun=apps/drv_rng_xu/manifest.xun \
		/apps/XuDrvRng.xapp/bin/main-x64.xex=build/xudrv_rng.xex \
		/bin/virtio_drvhost.elf=build/virtio_drvhost.elf \
		/bin/xucore_native.elf=build/xucore_native.elf \
		/bin/proccap.elf=build/proccap.elf \
		/bin/xucore_native.xex=build/xucore_native.xex \
		/apps/XuNative.xapp/manifest.xun=apps/native/manifest.xun \
		/apps/XuNative.xapp/bin/main-x64.xex=build/xucore_native.xex \
		/apps/XuHosted.xapp/manifest.xun=apps/hosted/manifest.xun \
		/apps/XuHosted.xapp/bin/main-x64.xex=build/xuos_hosted_app.xex \
		$(X64_HORIZON_DISK_ARGS) \
		/apps/XuScope.xapp/manifest.xun=apps/scope/manifest.xun \
		/apps/XuScope.xapp/bin/main-x64.xex=build/xuscope.xex \
		$(X64_FORGE_DISK_ARGS) \
		$(X64_PROMPT_DISK_ARGS) \
		$(X64_FOLIO_DISK_ARGS) \
		$(X64_ASSETS_DISK_ARGS) \
		/apps/XuAtelier.xapp/manifest.xun=apps/atelier/manifest.xun \
		/apps/XuAtelier.xapp/bin/main-x64.xex=build/xuatelier.xex \
		/apps/XuHallmark.xapp/manifest.xun=apps/hallmark/manifest.xun \
		/apps/XuHallmark.xapp/bin/main-x64.xex=build/xuhallmark.xex \
		/apps/XuInstaller.xapp/manifest.xun=apps/installer/manifest.xun \
		/apps/XuInstaller.xapp/bin/main-x64.xex=build/xuinstaller.xex \
		/apps/XuDesktop.xapp/manifest.xun=apps/desktop/manifest.xun \
		/apps/XuDesktop.xapp/bin/main-x64.xex=build/xudesktop.xex \
		/apps/XuDisplayD.xapp/manifest.xun=services/displayd/manifest.xun \
		/apps/XuDisplayD.xapp/bin/main-x64.xex=build/xudisplayd.xex \
		/apps/XuHerald.xapp/manifest.xun=services/herald/manifest.xun \
		/apps/XuHerald.xapp/bin/main-x64.xex=build/xuherald.xex \
		/apps/XuLifecycleD.xapp/manifest.xun=services/lifecycled/manifest.xun \
		/apps/XuLifecycleD.xapp/bin/main-x64.xex=build/xulifecycled.xex \
		/apps/XuPowerD.xapp/manifest.xun=services/powerd/manifest.xun \
		/apps/XuPowerD.xapp/bin/main-x64.xex=build/xupowerd.xex \
		/apps/XuPortalD.xapp/manifest.xun=services/portald/manifest.xun \
		/apps/XuPortalD.xapp/bin/main-x64.xex=build/xuportald.xex \
		/apps/XuXunpD.xapp/manifest.xun=services/xunpd/manifest.xun \
		/apps/XuXunpD.xapp/bin/main-x64.xex=build/xuxunpd.xex \
		/apps/XuPkgD.xapp/manifest.xun=services/pkgd/manifest.xun \
		/apps/XuPkgD.xapp/bin/main-x64.xex=build/xupkgd.xex \
		/apps/XuNetD.xapp/manifest.xun=services/netd/manifest.xun \
		/apps/XuNetD.xapp/bin/main-x64.xex=build/xunetd.xex \
		/apps/XuAudioD.xapp/manifest.xun=services/audiod/manifest.xun \
		/apps/XuAudioD.xapp/bin/main-x64.xex=build/xuaudiod.xex \
		/apps/XuSecAgentD.xapp/manifest.xun=services/secagentd/manifest.xun \
		/apps/XuSecAgentD.xapp/bin/main-x64.xex=build/xusecagentd.xex \
		/apps/XuKeychainD.xapp/manifest.xun=services/keychaind/manifest.xun \
		/apps/XuKeychainD.xapp/bin/main-x64.xex=build/xukeychaind.xex \
		/apps/XuMobile.xapp/manifest.xun=shells/mobile/manifest.xun \
		/apps/XuMobile.xapp/bin/main-x64.xex=build/xumobile.xex \
		/apps/XuEmbedded.xapp/manifest.xun=shells/embedded/manifest.xun \
		/apps/XuEmbedded.xapp/bin/main-x64.xex=build/xuembedded.xex \
		/bin/linux_app=build/linux_app \
		/bin/macos_app=build/macos_app \
		/bin/windows_app.exe=build/windows_app.exe \
		/lib/libxucocoa.elf=build/libxucocoa.elf \
		/lib/libxuwin32.elf=build/libxuwin32.elf \
		/bin/cocoa_demo_macos=build/cocoa_demo_macos \
		/bin/win32_gui_demo.exe=build/win32_gui_demo.exe \
		$(X64_EXTRA_DESKTOP_ARGS) \
		$(X64_XU_DISK_ARGS) \
		$(XU_ASSETS_DISK_ARGS)

build/nvme.img: scripts/mkfat32.py | build
	$(PYTHON) scripts/mkfat32.py build/nvme.img

build/sata.img: scripts/mkext2.py | build
	$(PYTHON) scripts/mkext2.py build/sata.img

check:
	$(XU) check --target=xuos-x64 $(DRV_RNG_XU_SRCS)
	$(PYTHON) scripts/check_layering.py
	$(PYTHON) scripts/check_versions.py
	$(PYTHON) scripts/audit_verify_literals.py --max-literal-hits 0
	$(XU) check --target=x64-none $(KERNEL_MAIN_SRCS)
	$(XU) check --target=x64-none userprog/vfs_ipc.xu
	$(XU) check --target=x64-none userprog/darwin_xnu.xu
	$(XU) check --target=x64-none apps/native/main.xu apps/native/sys_x64.xu
	$(XU) check --target=x64-none userprog/proccap.xu apps/native/sys_x64.xu
	$(XU) check --target=xuos-x64 apps/native/main.xu apps/native/sys_x64.xu
	$(XU) check --target=xuos-x64 $(HOSTED_APP_SRCS)
	$(XU) check apps/desktop
	$(XU) check --target=xuos-x64 apps/desktop
ifeq ($(WITH_HORIZON),1)
	@test -f "$(BROWSER_DIR)/xu.xun" || (echo "Missing Horizon repo at $(BROWSER_DIR); set HORIZON_ROOT=..." && exit 1)
	$(XU) check $(BROWSER_DIR)
	$(XU) check --target=xuos-x64 $(BROWSER_DIR)
endif
	$(XU) check --target=xuos-x64 apps/scope
ifeq ($(WITH_FORGE),1)
	@test -f "$(FORGE_DIR)/xu.xun" || (echo "Missing Forge repo at $(FORGE_DIR); set FORGE_ROOT=..." && exit 1)
	$(XU) check $(FORGE_DIR)
	$(XU) check --target=xuos-x64 $(FORGE_DIR)
endif
ifeq ($(WITH_PROMPT),1)
	@test -f "$(PROMPT_DIR)/xu.xun" || (echo "Missing Prompt repo at $(PROMPT_DIR); set PROMPT_ROOT=..." && exit 1)
	$(XU) check $(PROMPT_DIR)
	$(XU) check --target=xuos-x64 $(PROMPT_DIR)
endif
ifeq ($(WITH_FOLIO),1)
	@test -f "$(FOLIO_DIR)/xu.xun" || (echo "Missing Folio repo at $(FOLIO_DIR); set FOLIO_ROOT=..." && exit 1)
	$(XU) check $(FOLIO_DIR)
	$(XU) check --target=xuos-x64 $(FOLIO_DIR)
endif
ifeq ($(WITH_ASSETS),1)
	@test -f "$(ASSETS_APP_DIR)/xu.xun" || (echo "Missing Assets repo at $(ASSETS_APP_DIR); set XU_ASSETS_ROOT=..." && exit 1)
	$(XU) check $(ASSETS_APP_DIR)
	$(XU) check --target=xuos-x64 $(ASSETS_APP_DIR)
endif
	$(XU) check --target=xuos-x64 apps/atelier
	$(XU) check --target=xuos-x64 apps/hallmark
	$(XU) check --target=xuos-x64 apps/installer
	$(XU) check --lib compositor/protocol.xu compositor/layout.xu compositor/displayd.xu compositor/displayd_client_host.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 compositor/protocol.xu compositor/layout.xu compositor/displayd.xu compositor/displayd_client_xuos.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-x64 services/displayd
	$(XU) check --lib sysd/protocol.xu sysd/policy.xu sysd/runtime.xu sysd/daemon.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 sysd/protocol.xu sysd/policy.xu sysd/runtime.xu sysd/daemon.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-x64 services/herald
	$(XU) check --target=xuos-x64 services/lifecycled
	$(XU) check --target=xuos-x64 services/powerd
	$(XU) check --target=xuos-x64 services/portald
	$(XU) check --lib xunp/protocol.xu xunp/frontend.xu xunp/transport.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 xunp/protocol.xu xunp/frontend.xu xunp/transport.xu $(SYS_PKG_SRCS)
	$(XU) check --lib pkg/crypto.xu pkg/protocol.xu pkg/runtime.xu pkg/ota.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 pkg/crypto.xu pkg/protocol.xu pkg/runtime.xu pkg/ota.xu $(SYS_PKG_SRCS)
	$(XU) check --lib netstack/protocol.xu netstack/wire.xu netstack/crypto_tunnel.xu netstack/tls13.xu netstack/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 netstack/protocol.xu netstack/wire.xu netstack/crypto_tunnel.xu netstack/tls13.xu netstack/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --lib audio/protocol.xu audio/mixer.xu audio/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-x64 audio/protocol.xu audio/mixer.xu audio/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-x64 services/xunpd
	$(XU) check --target=xuos-x64 services/pkgd
	$(XU) check --target=xuos-x64 services/netd
	$(XU) check --target=xuos-x64 services/audiod
	$(XU) check --target=xuos-x64 services/secagentd
	$(XU) check --target=xuos-x64 services/keychaind
	$(XU) check --target=xuos-x64 shells/mobile
	$(XU) check --target=xuos-x64 shells/embedded
	$(XU) check --target=x64-none --cfg=release $(KERNEL_RELEASE_SRCS)

qemu: build/os.elf build/disk.img build/nvme.img build/sata.img build/hostshare/hello_host.txt
	$(QEMU) -m 512M -cpu $(CPU_FLAGS) -smp 2 -kernel build/os.elf -drive file=build/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-pci,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=nvme0 -device nvme,serial=xuos0,drive=nvme0 -drive file=build/sata.img,if=none,format=raw,id=sata0 -device ich9-ahci,id=ahci -device ide-hd,drive=sata0,bus=ahci.0 -device virtio-rng-pci -device virtio-gpu-pci -device virtio-tablet-pci -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -audiodev none,id=snd0 -device AC97,audiodev=snd0 -fsdev local,id=fsdev0,path=build/hostshare,security_model=none -device virtio-9p-pci,fsdev=fsdev0,mount_tag=hostshare -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial stdio -display none -no-reboot

gui: build/os.elf build/disk.img build/nvme.img build/sata.img build/hostshare/hello_host.txt
	$(QEMU) -accel tcg,thread=multi -M pc,vmport=on -m 512M -cpu $(CPU_FLAGS) -smp 2 -vga std -global VGA.refresh_rate=120 -display cocoa,show-cursor=off -kernel build/os.elf -append ui -drive file=build/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-pci,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=nvme0 -device nvme,serial=xuos0,drive=nvme0 -drive file=build/sata.img,if=none,format=raw,id=sata0 -device ich9-ahci,id=ahci -device ide-hd,drive=sata0,bus=ahci.0 -device virtio-rng-pci -device virtio-gpu-pci -device virtio-tablet-pci -device qemu-xhci,id=xhci -audiodev coreaudio,id=snd0 -device AC97,audiodev=snd0 -fsdev local,id=fsdev0,path=build/hostshare,security_model=none -device virtio-9p-pci,fsdev=fsdev0,mount_tag=hostshare -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial stdio -no-reboot

gui-console: build/os.elf build/disk.img build/nvme.img build/sata.img build/hostshare/hello_host.txt
	$(QEMU) -accel tcg,thread=multi -M pc,vmport=on -m 512M -cpu $(CPU_FLAGS) -smp 2 -vga std -global VGA.refresh_rate=120 -display cocoa,show-cursor=off -kernel build/os.elf -drive file=build/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-pci,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=nvme0 -device nvme,serial=xuos0,drive=nvme0 -drive file=build/sata.img,if=none,format=raw,id=sata0 -device ich9-ahci,id=ahci -device ide-hd,drive=sata0,bus=ahci.0 -device virtio-rng-pci -device virtio-gpu-pci -device virtio-tablet-pci -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -audiodev coreaudio,id=snd0 -device AC97,audiodev=snd0 -fsdev local,id=fsdev0,path=build/hostshare,security_model=none -device virtio-9p-pci,fsdev=fsdev0,mount_tag=hostshare -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial stdio -no-reboot

verify: build/os.elf build/disk.img build/nvme.img build/sata.img build/desktop_linux build/desktop_macos
	WITH_HORIZON=$(WITH_HORIZON) WITH_FORGE=$(WITH_FORGE) WITH_PROMPT=$(WITH_PROMPT) WITH_FOLIO=$(WITH_FOLIO) WITH_ASSETS=$(WITH_ASSETS) XU_ASSETS_ROOT=$(XU_ASSETS_ROOT) $(PYTHON) scripts/verify_qemu.py

verify-release: build/os_release.elf build/disk.img build/nvme.img build/sata.img
	$(PYTHON) scripts/verify_release.py

verify-initrd: build/os.elf build/os_release.elf build/disk.img
	$(PYTHON) scripts/verify_iso.py --mode initrd

EFI_X64_CFLAGS := -ffreestanding -fno-stack-protector -fPIE -mno-red-zone -mno-sse -mno-mmx -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror

build/crt0_efi_x64.o: arch/x86_64/efi/crt0_efi.S | build
	$(CROSS_CC) $(EFI_X64_CFLAGS) -c $< -o $@

build/bootx64.o: arch/x86_64/efi/bootx64.c arch/common/efi_boot_ro.h arch/common/xufs_ro.h arch/common/iso9660_ro.h arch/common/inflate_ro.h | build
	$(CROSS_CC) $(EFI_X64_CFLAGS) -c $< -o $@

build/bootx64.so: arch/x86_64/efi/efi.lds build/crt0_efi_x64.o build/bootx64.o | build
	$(CROSS_LD) -T arch/x86_64/efi/efi.lds -shared -Bsymbolic --no-undefined -nostdlib -znocombreloc build/crt0_efi_x64.o build/bootx64.o -o $@

build/BOOTX64.EFI: build/bootx64.so | build
	$(CROSS_OBJCOPY) -O binary $< $@

BIOS_X86_CFLAGS := -m32 -ffreestanding -nostdinc -fno-pie -fno-stack-protector -mno-sse -mno-mmx -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror

build/bios_mbr.o: arch/x86_64/bios/mbr.S | build
	$(CROSS_AS) --32 $< -o $@

build/BIOS_MBR.BIN: build/bios_mbr.o | build
	$(CROSS_LD) -m elf_i386 -Ttext 0x7C00 --oformat binary $< -o $@
	@$(PYTHON) -c 'import os,sys; sz=os.path.getsize("$@"); assert 0 < sz <= 440, f"BIOS_MBR.BIN size {sz} exceeds 440 bytes"'

build/bios_stage2_entry.o: arch/x86_64/bios/stage2_entry.S | build
	$(CROSS_AS) --32 $< -o $@

build/bios_stage2.o: arch/x86_64/bios/stage2.c arch/common/xufs_ro.h | build
	$(CROSS_CC) $(BIOS_X86_CFLAGS) -c $< -o $@

build/bios_stage2.elf: arch/x86_64/bios/stage2.lds build/bios_stage2_entry.o build/bios_stage2.o | build
	$(CROSS_LD) -m elf_i386 -T arch/x86_64/bios/stage2.lds -nostdlib build/bios_stage2_entry.o build/bios_stage2.o -o $@

build/BIOS_ST2.BIN: build/bios_stage2.elf | build
	$(CROSS_OBJCOPY) -O binary $< $@
	@$(PYTHON) -c 'import os,sys; sz=os.path.getsize("$@"); assert 0 < sz <= 24576, f"BIOS_ST2.BIN size {sz} exceeds 24576 bytes"'

iso: build/os.elf build/os_release.elf build/BOOTX64.EFI build/BIOS_MBR.BIN build/BIOS_ST2.BIN build/disk.img
	$(PYTHON) scripts/package_images.py --arch x86_64-iso --version "v$$(python3 -c 'import re; print(re.search(r"^version:\s*!ver\s+(\S+)", open("xu.xun", encoding="utf-8").read(), re.M).group(1))')" --out-dir dist

usb: build/os.elf build/os_release.elf build/BOOTX64.EFI build/BIOS_MBR.BIN build/BIOS_ST2.BIN build/disk.img
	$(PYTHON) scripts/package_images.py --arch x86_64-usb --version "v$$(python3 -c 'import re; print(re.search(r"^version:\s*!ver\s+(\S+)", open("xu.xun", encoding="utf-8").read(), re.M).group(1))')" --out-dir dist

verify-installer: iso iso-arm64
	$(PYTHON) scripts/verify_installer.py --arch x86_64 --iso "dist/xuos-v$$(python3 -c 'import re; print(re.search(r"^version:\s*!ver\s+(\S+)", open("xu.xun", encoding="utf-8").read(), re.M).group(1))')-x86_64.iso"
	$(PYTHON) scripts/verify_installer.py --arch arm64 --iso "dist/xuos-v$$(python3 -c 'import re; print(re.search(r"^version:\s*!ver\s+(\S+)", open("xu.xun", encoding="utf-8").read(), re.M).group(1))')-arm64.iso"

clean:
	rm -rf build

# Embedded XuOS boot image for the ESP32-P4 rev 3.x. Run in an ESP-IDF
# toolchain environment so riscv32-esp-elf-gcc and python -m esptool are available.
ESP32P4_CC ?= riscv32-esp-elf-gcc
ESP32P4_OBJCOPY ?= riscv32-esp-elf-objcopy
ESP32P4_FLAGS := -march=rv32imafc_zicsr_zifencei -mabi=ilp32f
ESP32P4_PIE_FLAGS := -march=rv32imafcb_zicsr_zifencei_zaamo_zalrsc_xesploop_xespv -mabi=ilp32f
XUMOS_ROOT ?= $(if $(wildcard ../xumos),$(abspath ../xumos),$(abspath ../../xumos))
ESP32P4_PKG_CORE_DEPS := $(wildcard arch/esp32p4/hal/*.xu arch/esp32p4/bus/*.xu arch/esp32p4/input/*.xu arch/esp32p4/disp/*.xu arch/esp32p4/storage/*.xu arch/esp32p4/wireless/*.xu arch/esp32p4/xunp/*.xu arch/esp32p4/usb/*.xu arch/esp32p4/bridge/*.xu)
ESP32P4_XU_SRCS := arch/esp32p4/main.xu
ESP32P4_RELEASE_XU_SRCS := arch/esp32p4/main.xu
ESP32P4_DEPS := $(ESP32P4_PKG_CORE_DEPS) arch/esp32p4/diag/diag_p4.xu
ESP32P4_RELEASE_DEPS := $(ESP32P4_PKG_CORE_DEPS) arch/esp32p4/diag/diag_stub_p4.xu
EMBEDDED_CORE_XU_SRCS := $(filter-out arch/embedded/selftest.xu,$(wildcard arch/embedded/*.xu)) $(KERNEL_KCONFIG_SRCS) $(XKERNEL_CORE_PKG_SRCS) $(DRIVER_CORE_PKG_SRCS)
EMBEDDED_XU_SRCS := $(wildcard arch/embedded/*.xu) $(KERNEL_KCONFIG_SRCS) $(XKERNEL_CORE_PKG_SRCS) $(XKERNEL_DIAG_PKG_SRCS) $(DRIVER_CORE_PKG_SRCS) $(DRIVER_SIM_PKG_SRCS) $(SURFACE_PKG_SRCS)
XUMOS_XU_SRCS := $(wildcard $(XUMOS_ROOT)/shell/*.xu) $(wildcard $(XUMOS_ROOT)/xu/*.xu)
XUOS_LATTICE_XU_SRC := $(XUMOS_ROOT)/components/xuos_lattice/xuos_lattice_gfx.xu

.PHONY: esp32p4 esp32p4-objs esp32p4-flash check-esp32p4
ESP32P4_OBJS := build/esp32p4/boot_s.o build/esp32p4/pie_fast_s.o build/esp32p4/p4_assets_s.o build/esp32p4/xuos_lattice_span_s.o build/esp32p4/xex_entry_s.o build/esp32p4/kernel.o build/esp32p4/xumos_app.o build/esp32p4/xuos_lattice_xu.o
esp32p4-objs: $(ESP32P4_OBJS)
esp32p4: build/esp32p4/xuos.bin

check-esp32p4:
	$(XU) check --target=esp32p4 --cfg=profile_embedded $(ESP32P4_XU_SRCS) $(EMBEDDED_XU_SRCS)
	$(XU) check --target=esp32p4 --cfg=release --cfg=profile_embedded $(ESP32P4_RELEASE_XU_SRCS) $(EMBEDDED_CORE_XU_SRCS)

ESP32P4_PORT ?= /dev/cu.usbmodem21201

esp32p4-flash: build/esp32p4/xuos.bin
	$(PYTHON) -m esptool --chip esp32p4 -p $(ESP32P4_PORT) -b 460800 --before default-reset --after hard-reset write-flash 0x10000 $<

build/esp32p4:
	mkdir -p $@

build/esp32p4/kernel_raw.o: $(ESP32P4_XU_SRCS) $(ESP32P4_DEPS) $(EMBEDDED_XU_SRCS) | build/esp32p4 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target esp32p4 --cfg=profile_embedded --allow-int64-pairs --emit-obj -o $@ $(ESP32P4_XU_SRCS) $(EMBEDDED_XU_SRCS)

build/esp32p4/kernel.o: build/esp32p4/kernel_raw.o arch/esp32p4/exports.syms
	$(ESP32P4_OBJCOPY) --redefine-syms=arch/esp32p4/exports.syms $< $@

$(XUMOS_ROOT)/build/canvas.xex: $(XUMOS_ROOT)/apps/canvas/app_canvas.xu $(XUMOS_ROOT)/apps/canvas/entry.xu $(XUMOS_ROOT)/apps/canvas/host.xu $(XUMOS_ROOT)/apps/canvas/entry.S $(XUMOS_ROOT)/apps/canvas/rv32.ld $(XUMOS_ROOT)/main/xumos_canvas_abi.h $(XUMOS_ROOT)/main/xumos_canvas_imports.def $(XUMOS_ROOT)/shell/gfx.xu $(XUMOS_ROOT)/shell/gesture.xu $(XUMOS_ROOT)/shell/theme.xu | build/esp32p4
	mkdir -p $(XUMOS_ROOT)/build build/esp32p4/canvas_xu_stage
	rm -rf build/esp32p4/canvas_xu_stage/*
	cp $(XUMOS_ROOT)/apps/canvas/app_canvas.xu $(XUMOS_ROOT)/apps/canvas/entry.xu $(XUMOS_ROOT)/apps/canvas/host.xu $(XUMOS_ROOT)/shell/gfx.xu $(XUMOS_ROOT)/shell/gesture.xu $(XUMOS_ROOT)/shell/theme.xu build/esp32p4/canvas_xu_stage/
	$(XU) build --target esp32p4 --allow-int64-pairs --emit-obj -o $(XUMOS_ROOT)/build/canvas.o build/esp32p4/canvas_xu_stage/*.xu
	$(ESP32P4_CC) -march=rv32imafc_zicsr_zifencei -mabi=ilp32f -mno-relax -nostdlib -Wl,--emit-relocs,--no-relax -Wl,-T,"$(XUMOS_ROOT)/apps/canvas/rv32.ld" -I"$(XUMOS_ROOT)/main" "$(XUMOS_ROOT)/apps/canvas/entry.S" "$(XUMOS_ROOT)/build/canvas.o" -o "$(XUMOS_ROOT)/build/canvas.elf"
	XUMOS_ROOT="$(XUMOS_ROOT)" $(PYTHON) "$(XUMOS_ROOT)/tools/pack_xex.py" --abi-header "$(XUMOS_ROOT)/main/xumos_canvas_abi.h" --abi-prefix XUMOS_CANVAS "$(XUMOS_ROOT)/build/canvas.elf" $@

$(XUMOS_ROOT)/build/scrtest.xex: $(XUMOS_ROOT)/apps/scrtest/app_scrtest.xu $(XUMOS_ROOT)/apps/scrtest/entry.xu $(XUMOS_ROOT)/apps/scrtest/host.xu $(XUMOS_ROOT)/apps/scrtest/entry.S $(XUMOS_ROOT)/apps/scrtest/rv32.ld $(XUMOS_ROOT)/main/xumos_scrtest_abi.h $(XUMOS_ROOT)/main/xumos_scrtest_imports.def $(XUMOS_ROOT)/shell/gfx.xu $(XUMOS_ROOT)/shell/gesture.xu $(XUMOS_ROOT)/shell/theme.xu | build/esp32p4
	mkdir -p $(XUMOS_ROOT)/build build/esp32p4/scrtest_xu_stage
	rm -rf build/esp32p4/scrtest_xu_stage/*
	cp $(XUMOS_ROOT)/apps/scrtest/app_scrtest.xu $(XUMOS_ROOT)/apps/scrtest/entry.xu $(XUMOS_ROOT)/apps/scrtest/host.xu $(XUMOS_ROOT)/shell/gfx.xu $(XUMOS_ROOT)/shell/gesture.xu $(XUMOS_ROOT)/shell/theme.xu build/esp32p4/scrtest_xu_stage/
	$(XU) build --target esp32p4 --allow-int64-pairs --emit-obj -o $(XUMOS_ROOT)/build/scrtest.o build/esp32p4/scrtest_xu_stage/*.xu
	$(ESP32P4_CC) -march=rv32imafc_zicsr_zifencei -mabi=ilp32f -mno-relax -nostdlib -Wl,--emit-relocs,--no-relax -Wl,-T,"$(XUMOS_ROOT)/apps/scrtest/rv32.ld" -I"$(XUMOS_ROOT)/main" "$(XUMOS_ROOT)/apps/scrtest/entry.S" "$(XUMOS_ROOT)/build/scrtest.o" -o "$(XUMOS_ROOT)/build/scrtest.elf"
	XUMOS_ROOT="$(XUMOS_ROOT)" $(PYTHON) "$(XUMOS_ROOT)/tools/pack_xex.py" --abi-header "$(XUMOS_ROOT)/main/xumos_scrtest_abi.h" --abi-prefix XUMOS_SCRTEST "$(XUMOS_ROOT)/build/scrtest.elf" $@

build/esp32p4/p4_assets.S: scripts/gen_p4_assets.py \
		$(XUMOS_ROOT)/assets/font_zh.h \
		$(XUMOS_ROOT)/components/xuos_lattice/xuos_lattice_font_mono.h \
		$(XUMOS_ROOT)/main/xumos_prompt_imports.def \
		$(XUMOS_ROOT)/main/xumos_vellum_imports.def \
		$(XUMOS_ROOT)/main/xumos_canvas_imports.def \
		$(XUMOS_ROOT)/main/xumos_scrtest_imports.def \
		$(XUMOS_ROOT)/build/canvas.xex \
		$(XUMOS_ROOT)/build/scrtest.xex | build/esp32p4
	$(PYTHON) scripts/gen_p4_assets.py --xumos-root "$(XUMOS_ROOT)" --canvas-xex "$(XUMOS_ROOT)/build/canvas.xex" --scrtest-xex "$(XUMOS_ROOT)/build/scrtest.xex" --out $@

build/esp32p4/p4_assets_s.o: build/esp32p4/p4_assets.S | build/esp32p4
	$(ESP32P4_CC) $(ESP32P4_FLAGS) -c $< -o $@

build/esp32p4/xumos_app_raw.o: $(XUMOS_XU_SRCS) | build/esp32p4 $(wildcard $(XU))
	rm -rf build/esp32p4/xumos_xu_stage && mkdir -p build/esp32p4/xumos_xu_stage
	cp $(XUMOS_XU_SRCS) build/esp32p4/xumos_xu_stage/
	$(XU) build --target esp32p4 --allow-int64-pairs --emit-obj -o $@ build/esp32p4/xumos_xu_stage/*.xu

build/esp32p4/xumos_app.o: build/esp32p4/xumos_app_raw.o
	$(ESP32P4_OBJCOPY) \
		--redefine-sym xu_rt_init=xumos_app_rt_init \
		--redefine-sym xu_rt_init_sized=xumos_app_rt_init_sized \
		--redefine-sym _rt_bare_heap_live=_xumos_app_bare_heap_live \
		--redefine-sym _rt_bare_heap_peak=_xumos_app_bare_heap_peak \
		--redefine-sym _rt_bare_heap_allocs=_xumos_app_bare_heap_allocs \
		--redefine-sym _rt_bare_heap_frees=_xumos_app_bare_heap_frees \
		--redefine-sym _rt_bare_heap_error=_xumos_app_bare_heap_error \
		$< $@

build/esp32p4/xuos_lattice_raw.o: $(XUOS_LATTICE_XU_SRC) | build/esp32p4 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target esp32p4 --allow-int64-pairs --emit-obj -o $@ $<

build/esp32p4/xuos_lattice_xu.o: build/esp32p4/xuos_lattice_raw.o
	$(ESP32P4_OBJCOPY) \
		--redefine-sym xu_rt_init=xuos_lat_rt_init \
		--redefine-sym xu_rt_init_sized=xuos_lat_rt_init_sized \
		--redefine-sym _rt_bare_heap_live=_xuos_lat_bare_heap_live \
		--redefine-sym _rt_bare_heap_peak=_xuos_lat_bare_heap_peak \
		--redefine-sym _rt_bare_heap_allocs=_xuos_lat_bare_heap_allocs \
		--redefine-sym _rt_bare_heap_frees=_xuos_lat_bare_heap_frees \
		--redefine-sym _rt_bare_heap_error=_xuos_lat_bare_heap_error \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_begin_frame=xuos_lattice_begin_frame \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_present_rows=xuos_lattice_present_rows \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_set_backlight=xuos_lattice_set_backlight \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_blur_rect=xuos_lattice_blur_rect \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_fill_rrect=xuos_lattice_fill_rrect \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_stroke_rrect=xuos_lattice_stroke_rrect \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_set_grad_opts=xuos_lattice_set_grad_opts \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_fill_grad=xuos_lattice_fill_grad \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_drop_shadow=xuos_lattice_drop_shadow \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_fill_circle=xuos_lattice_fill_circle \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_draw_xu_logo=xuos_lattice_draw_xu_logo \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_draw_icon=xuos_lattice_draw_icon \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_draw_text=xuos_lattice_draw_text \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_text_width=xuos_lattice_text_width \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_set_global_alpha=xuos_lattice_set_global_alpha \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_set_clip=xuos_lattice_set_clip \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_capture_snapshot=xuos_lattice_capture_snapshot \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_restore_snapshot=xuos_lattice_restore_snapshot \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_restore_snapshot_rows=xuos_lattice_restore_snapshot_rows \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_restore_wp_rows=xuos_lattice_restore_wp_rows \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_invalidate_snapshot=xuos_lattice_invalidate_snapshot \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_set_blur_from_wp=xuos_lattice_set_blur_from_wp \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_surface_begin=xuos_lattice_surface_begin \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_surface_end=xuos_lattice_surface_end \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_surface_blit=xuos_lattice_surface_blit \
		--redefine-sym _rom_cb_xu_main_xuos_lattice_draw_line=xuos_lattice_draw_line \
		$< $@

build/esp32p4/boot_s.o: arch/esp32p4/boot.S | build/esp32p4
	$(ESP32P4_CC) $(ESP32P4_FLAGS) -c $< -o $@

build/esp32p4/pie_fast_s.o: arch/esp32p4/pie_fast.S | build/esp32p4
	$(ESP32P4_CC) $(ESP32P4_PIE_FLAGS) -c $< -o $@

build/esp32p4/xuos_lattice_span_s.o: $(XUMOS_ROOT)/components/xuos_lattice/xuos_lattice_span_rv32.S | build/esp32p4
	$(ESP32P4_CC) $(ESP32P4_PIE_FLAGS) -c $< -o $@

build/esp32p4/xex_entry_s.o: $(XUMOS_ROOT)/xu/xex_entry.S | build/esp32p4
	$(ESP32P4_CC) $(ESP32P4_FLAGS) -c $< -o $@

build/esp32p4/xuos.elf: $(ESP32P4_OBJS) arch/esp32p4/linker.ld
	$(ESP32P4_CC) $(ESP32P4_FLAGS) -nostdlib -Wl,-T,arch/esp32p4/linker.ld \
		-Wl,-T,"$(IDF_PATH)/components/esp_rom/esp32p4/ld/esp32p4.rom.ld" \
		-Wl,-T,"$(IDF_PATH)/components/soc/esp32p4/ld/esp32p4.peripherals.ld" \
		$(filter %.o,$^) -o $@

build/esp32p4/xuos.bin: build/esp32p4/xuos.elf
	$(PYTHON) -m esptool --chip esp32p4 elf2image --flash-mode dio --flash-freq 80m --flash-size 16MB \
		--min-rev-full 300 --max-rev-full 399 --flash-mmu-page-size 64KB --elf-sha256-offset 0xb0 -o $@ $<

.PHONY: verify-embedded
verify-embedded: build/qemu32/rv32.elf build/qemu32/thumb.elf
	$(PYTHON) scripts/verify_embedded.py

build/qemu32:
	mkdir -p $@

build/qemu32/app_rv32.xex: apps/embedded_xex/main.xu scripts/xuos_sign.py | build/qemu32 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-rv32 $(XEX_BUILD_FLAGS) --allow-int64-pairs apps/embedded_xex/main.xu -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/qemu32/app_arm32.xex: apps/embedded_xex/main.xu scripts/xuos_sign.py | build/qemu32 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-arm32 $(XEX_BUILD_FLAGS) --allow-int64-pairs apps/embedded_xex/main.xu -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/qemu32/gen_xex_rv32.xu: build/qemu32/app_rv32.xex scripts/embed_xex32.py | build/qemu32
	$(PYTHON) scripts/embed_xex32.py build/qemu32/app_rv32.xex $@ '$$riscv32' --pkg '@xuos/arch/qemu32/xex'

build/qemu32/gen_xex_thumb.xu: build/qemu32/app_arm32.xex scripts/embed_xex32.py | build/qemu32
	$(PYTHON) scripts/embed_xex32.py build/qemu32/app_arm32.xex $@ '$$thumb' --pkg '@xuos/arch/qemu32/xex'

QEMU32_XEX_DEPS := arch/qemu32/xex/xex_runner.xu arch/qemu32/xex/xex_exec_rv32.xu arch/qemu32/xex/xex_exec_thumb.xu
QEMU32_RV32_SRCS := arch/qemu32/main.xu build/qemu32/gen_xex_rv32.xu $(EMBEDDED_XU_SRCS)
QEMU32_THUMB_SRCS := arch/qemu32/main.xu build/qemu32/gen_xex_thumb.xu $(EMBEDDED_XU_SRCS)

build/qemu32/rv32.elf: $(QEMU32_RV32_SRCS) $(QEMU32_XEX_DEPS) | build/qemu32 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target riscv32imac-none --cfg=profile_embedded --allow-int64-pairs -o $@ $(QEMU32_RV32_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

build/qemu32/thumb.elf: $(QEMU32_THUMB_SRCS) $(QEMU32_XEX_DEPS) | build/qemu32 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target thumbv7em-none --cfg=profile_embedded --allow-int64-pairs -o $@ $(QEMU32_THUMB_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

QEMU_AARCH64 ?= qemu-system-aarch64
ARM64_ACCEL ?= $(shell if [ "$$(uname -s)-$$(uname -m)" = "Darwin-arm64" ]; then echo "-accel hvf -cpu host"; else echo "-accel tcg,thread=multi -cpu max"; fi)

.PHONY: arm64 arm64-release arm64-mobile-release verify-arm64 verify-arm64-release verify-arm64-mobile check-arm64 qemu-arm64 gui-arm64

arm64: build/arm64/arm64.elf build/arm64/arm64.img build/arm64/disk.img build/nvme.img build/sata.img build/arm64/libxudf_arm64.a

arm64-release: build/arm64/arm64_release.elf build/arm64/arm64_release.img

arm64-mobile-release: build/arm64/arm64_mobile_release.elf build/arm64/arm64_mobile_release.img

build/arm64:
	mkdir -p $@

build/arm64/app_arm64.xex: apps/arm64_xex/main.xu scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) apps/arm64_xex/main.xu -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xucore_native_arm64.xex: apps/native/main.xu apps/native/sys_arm64.xu scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) apps/native/main.xu apps/native/sys_arm64.xu -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@
	$(PYTHON) scripts/xuos_sign.py gen-pkg-fixtures $@ bin/main-arm64.xex $@.pkgfix

build/arm64/xuos_hosted_arm64.xex: $(HOSTED_APP_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(HOSTED_APP_SRCS) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

$(foreach s,$(XEX_SPECS),$(eval $(call ARM64_XEX_RULE,$(word 1,$(subst :, ,$(s))),$(word 2,$(subst :, ,$(s))),$(word 3,$(subst :, ,$(s))))))

build/arm64/xubrowser_arm64.xex: $(BROWSER_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	@test -f "$(BROWSER_DIR)/xu.xun" || (echo "Missing Horizon repo at $(BROWSER_DIR); set HORIZON_ROOT=..." && exit 1)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(BROWSER_DIR) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xuforge_arm64.xex: $(FORGE_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	@test -f "$(FORGE_DIR)/xu.xun" || (echo "Missing Forge repo at $(FORGE_DIR); set FORGE_ROOT=..." && exit 1)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(FORGE_DIR) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xuprompt_arm64.xex: $(PROMPT_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	@test -f "$(PROMPT_DIR)/xu.xun" || (echo "Missing Prompt repo at $(PROMPT_DIR); set PROMPT_ROOT=..." && exit 1)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(PROMPT_DIR) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xufolio_arm64.xex: $(FOLIO_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	@test -f "$(FOLIO_DIR)/xu.xun" || (echo "Missing Folio repo at $(FOLIO_DIR); set FOLIO_ROOT=..." && exit 1)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(FOLIO_DIR) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/xuassets_arm64.xex: $(ASSETS_APP_SRCS) scripts/xuos_sign.py | build/arm64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	@test -f "$(ASSETS_APP_DIR)/xu.xun" || (echo "Missing Assets repo at $(ASSETS_APP_DIR); set XU_ASSETS_ROOT=..." && exit 1)
	$(XU) build --target=xuos-arm64 $(XEX_BUILD_FLAGS) $(ASSETS_APP_DIR) -o $@
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/arm64/linux_arm64_app: userprog/guest_cli.xu | build/arm64 $(wildcard $(XU))
	$(XU) build --target=linux-arm64 userprog/guest_cli.xu -o $@

build/arm64/macos_arm64_app: userprog/guest_cli.xu | build/arm64 $(wildcard $(XU))
	$(XU) build --target=macos-arm64 userprog/guest_cli.xu -o $@

build/arm64/windows_arm64_app.exe: userprog/guest_cli.xu | build/arm64 $(wildcard $(XU))
	$(XU) build --target=windows-arm64 userprog/guest_cli.xu -o $@

ARM64_GUEST_BINS := build/arm64/linux_arm64_app build/arm64/macos_arm64_app build/arm64/windows_arm64_app.exe

ARM64_XEX_BINS := build/arm64/app_arm64.xex build/arm64/xudrv_rng.xex build/arm64/xucore_native_arm64.xex build/arm64/xuos_hosted_arm64.xex build/arm64/xudesktop_arm64.xex $(ARM64_HORIZON_XEX) build/arm64/xuscope_arm64.xex $(ARM64_FORGE_XEX) $(ARM64_PROMPT_XEX) $(ARM64_FOLIO_XEX) $(ARM64_ASSETS_XEX) build/arm64/xuatelier_arm64.xex build/arm64/xuhallmark_arm64.xex build/arm64/xuinstaller_arm64.xex build/arm64/xudisplayd_arm64.xex build/arm64/xuherald_arm64.xex build/arm64/xulifecycled_arm64.xex build/arm64/xupowerd_arm64.xex build/arm64/xuportald_arm64.xex build/arm64/xuxunpd_arm64.xex build/arm64/xupkgd_arm64.xex build/arm64/xunetd_arm64.xex build/arm64/xuaudiod_arm64.xex build/arm64/xusecagentd_arm64.xex build/arm64/xukeychaind_arm64.xex build/arm64/xumobile_arm64.xex build/arm64/xuembedded_arm64.xex

build/arm64/disk.img: $(ARM64_XEX_BINS) $(ARM64_GUEST_BINS) $(ARM64_XU_DEPS) build/arm64/virtio_drvhost_arm64.elf apps/drv_rng_xu/manifest.xun apps/native/manifest.xun apps/hosted/manifest.xun $(ARM64_HORIZON_MANIFEST) apps/scope/manifest.xun $(ARM64_FORGE_MANIFEST) $(ARM64_PROMPT_MANIFEST) $(ARM64_FOLIO_MANIFEST) $(ARM64_ASSETS_MANIFEST) apps/atelier/manifest.xun apps/hallmark/manifest.xun apps/installer/manifest.xun apps/desktop/manifest.xun services/displayd/manifest.xun services/herald/manifest.xun services/lifecycled/manifest.xun services/powerd/manifest.xun services/portald/manifest.xun services/xunpd/manifest.xun services/pkgd/manifest.xun services/netd/manifest.xun services/audiod/manifest.xun services/secagentd/manifest.xun services/keychaind/manifest.xun shells/mobile/manifest.xun shells/embedded/manifest.xun $(XU_ASSETS_DEPS) scripts/mkdisk.py | build/arm64
	$(PYTHON) scripts/mkdisk.py build/arm64/disk.img \
		/bin/virtio_drvhost_arm64.elf=build/arm64/virtio_drvhost_arm64.elf \
		/bin/xudrv_rng.xex=build/arm64/xudrv_rng.xex \
		/apps/XuDrvRng.xapp/manifest.xun=apps/drv_rng_xu/manifest.xun \
		/apps/XuDrvRng.xapp/bin/main-arm64.xex=build/arm64/xudrv_rng.xex \
		/bin/xucore_native.xex=build/arm64/xucore_native_arm64.xex \
		/bin/linux_arm64_app=build/arm64/linux_arm64_app \
		/bin/macos_arm64_app=build/arm64/macos_arm64_app \
		/bin/windows_arm64_app.exe=build/arm64/windows_arm64_app.exe \
		$(ARM64_XU_DISK_ARGS) \
		/apps/XuNative.xapp/manifest.xun=apps/native/manifest.xun \
		/apps/XuNative.xapp/bin/main-arm64.xex=build/arm64/xucore_native_arm64.xex \
		/apps/XuHosted.xapp/manifest.xun=apps/hosted/manifest.xun \
		/apps/XuHosted.xapp/bin/main-arm64.xex=build/arm64/xuos_hosted_arm64.xex \
		$(ARM64_HORIZON_DISK_ARGS) \
		/apps/XuScope.xapp/manifest.xun=apps/scope/manifest.xun \
		/apps/XuScope.xapp/bin/main-arm64.xex=build/arm64/xuscope_arm64.xex \
		$(ARM64_FORGE_DISK_ARGS) \
		$(ARM64_PROMPT_DISK_ARGS) \
		$(ARM64_FOLIO_DISK_ARGS) \
		$(ARM64_ASSETS_DISK_ARGS) \
		/apps/XuAtelier.xapp/manifest.xun=apps/atelier/manifest.xun \
		/apps/XuAtelier.xapp/bin/main-arm64.xex=build/arm64/xuatelier_arm64.xex \
		/apps/XuHallmark.xapp/manifest.xun=apps/hallmark/manifest.xun \
		/apps/XuHallmark.xapp/bin/main-arm64.xex=build/arm64/xuhallmark_arm64.xex \
		/apps/XuInstaller.xapp/manifest.xun=apps/installer/manifest.xun \
		/apps/XuInstaller.xapp/bin/main-arm64.xex=build/arm64/xuinstaller_arm64.xex \
		/apps/XuDesktop.xapp/manifest.xun=apps/desktop/manifest.xun \
		/apps/XuDesktop.xapp/bin/main-arm64.xex=build/arm64/xudesktop_arm64.xex \
		/apps/XuDisplayD.xapp/manifest.xun=services/displayd/manifest.xun \
		/apps/XuDisplayD.xapp/bin/main-arm64.xex=build/arm64/xudisplayd_arm64.xex \
		/apps/XuHerald.xapp/manifest.xun=services/herald/manifest.xun \
		/apps/XuHerald.xapp/bin/main-arm64.xex=build/arm64/xuherald_arm64.xex \
		/apps/XuLifecycleD.xapp/manifest.xun=services/lifecycled/manifest.xun \
		/apps/XuLifecycleD.xapp/bin/main-arm64.xex=build/arm64/xulifecycled_arm64.xex \
		/apps/XuPowerD.xapp/manifest.xun=services/powerd/manifest.xun \
		/apps/XuPowerD.xapp/bin/main-arm64.xex=build/arm64/xupowerd_arm64.xex \
		/apps/XuPortalD.xapp/manifest.xun=services/portald/manifest.xun \
		/apps/XuPortalD.xapp/bin/main-arm64.xex=build/arm64/xuportald_arm64.xex \
		/apps/XuXunpD.xapp/manifest.xun=services/xunpd/manifest.xun \
		/apps/XuXunpD.xapp/bin/main-arm64.xex=build/arm64/xuxunpd_arm64.xex \
		/apps/XuPkgD.xapp/manifest.xun=services/pkgd/manifest.xun \
		/apps/XuPkgD.xapp/bin/main-arm64.xex=build/arm64/xupkgd_arm64.xex \
		/apps/XuNetD.xapp/manifest.xun=services/netd/manifest.xun \
		/apps/XuNetD.xapp/bin/main-arm64.xex=build/arm64/xunetd_arm64.xex \
		/apps/XuAudioD.xapp/manifest.xun=services/audiod/manifest.xun \
		/apps/XuAudioD.xapp/bin/main-arm64.xex=build/arm64/xuaudiod_arm64.xex \
		/apps/XuSecAgentD.xapp/manifest.xun=services/secagentd/manifest.xun \
		/apps/XuSecAgentD.xapp/bin/main-arm64.xex=build/arm64/xusecagentd_arm64.xex \
		/apps/XuKeychainD.xapp/manifest.xun=services/keychaind/manifest.xun \
		/apps/XuKeychainD.xapp/bin/main-arm64.xex=build/arm64/xukeychaind_arm64.xex \
		/apps/XuMobile.xapp/manifest.xun=shells/mobile/manifest.xun \
		/apps/XuMobile.xapp/bin/main-arm64.xex=build/arm64/xumobile_arm64.xex \
		/apps/XuEmbedded.xapp/manifest.xun=shells/embedded/manifest.xun \
		/apps/XuEmbedded.xapp/bin/main-arm64.xex=build/arm64/xuembedded_arm64.xex \
		$(XU_ASSETS_DISK_ARGS)

build/arm64/gen_xex_arm64.xu: build/arm64/app_arm64.xex scripts/embed_xex32.py | build/arm64
	$(PYTHON) scripts/embed_xex32.py build/arm64/app_arm64.xex $@ '$$arm64' --pkg '@xuos/arch/arm64/shell' --tag '$$!cfg(release)'

ARM64_COMMON_SHARED_SRCS := $(KERNEL_SHARED_HAL_SRCS) $(KERNEL_DRV_NET) $(KERNEL_DRV_SHARED) $(KERNEL_FS_SRCS) $(KERNEL_NET_SRCS) $(KERNEL_XUCORE_SRCS)
ARM64_RELEASE_DEPS := $(KERNEL_KCONFIG_SRCS) $(ARM64_COMMON_SHARED_SRCS) $(KERNEL_CORE_PKG_SRCS)
ARM64_SHARED_DEPS := $(ARM64_RELEASE_DEPS) $(DRIVER_SIM_PKG_SRCS) $(KERNEL_SHARED_DIAG_SRCS) $(SURFACE_PKG_SRCS)
ARM64_SHARED_SRCS := arch/embedded/hal.xu arch/embedded/scheduler.xu arch/embedded/preempt_sched.xu
ARM64_PKG_CORE_SRCS := arch/arm64/hal/uart_mmu.xu arch/arm64/hal/smmuv3.xu arch/arm64/hal/smp_arm64.xu arch/arm64/drivers/virtio_arm64.xu arch/arm64/drivers/pcie_blk_arm64.xu arch/arm64/drivers/xhci_arm64.xu arch/arm64/drivers/gop_console_arm64.xu arch/arm64/drivers/vmware_svga3_arm64.xu arch/arm64/drivers/pcie_net_arm64.xu arch/arm64/proc/proc_arm64.xu arch/arm64/proc/sched_arm64.xu arch/arm64/proc/drvhost_arm64.xu arch/arm64/proc/vfs_arm64.xu arch/arm64/proc/guest_arm64.xu arch/arm64/shell/shell_arm64.xu
ARM64_PKG_MOBILE_CORE_SRCS := $(filter-out arch/arm64/proc/guest_arm64.xu,$(ARM64_PKG_CORE_SRCS)) arch/arm64/proc/guest_stub_arm64.xu
ARM64_PKG_DIAG_SRCS := arch/arm64/shell/diag_arm64.xu arch/arm64/shell/xex_arm64.xu
ARM64_PKG_STUB_SRCS := arch/arm64/shell/diag_stub_arm64.xu
ARM64_XU_SRCS := arch/arm64/main.xu build/arm64/gen_xex_arm64.xu $(ARM64_SHARED_SRCS)
ARM64_RELEASE_XU_SRCS := arch/arm64/main.xu

build/arm64/arm64.elf: $(ARM64_XU_SRCS) $(ARM64_PKG_CORE_SRCS) $(ARM64_PKG_DIAG_SRCS) $(ARM64_SHARED_DEPS) | build/arm64 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target=arm64-none -o $@ $(ARM64_XU_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

build/arm64/arm64.img: build/arm64/arm64.elf scripts/mkarm64img.py | build/arm64
	$(PYTHON) scripts/mkarm64img.py build/arm64/arm64.elf $@

build/arm64/arm64_release.elf: $(ARM64_RELEASE_XU_SRCS) $(ARM64_PKG_CORE_SRCS) $(ARM64_PKG_STUB_SRCS) $(ARM64_RELEASE_DEPS) | build/arm64 $(wildcard $(XU))
	XU_SYMMAP=build/arm64/arm64_release.symmap $(XU) build --profile=freestanding --target=arm64-none --cfg=release -o $@ $(ARM64_RELEASE_XU_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

build/arm64/arm64_release.img: build/arm64/arm64_release.elf scripts/mkarm64img.py | build/arm64
	$(PYTHON) scripts/mkarm64img.py build/arm64/arm64_release.elf $@

build/arm64/arm64_mobile_release.elf: $(ARM64_RELEASE_XU_SRCS) $(ARM64_PKG_MOBILE_CORE_SRCS) $(ARM64_PKG_STUB_SRCS) $(ARM64_RELEASE_DEPS) | build/arm64 $(wildcard $(XU))
	XU_SYMMAP=build/arm64/arm64_mobile_release.symmap $(XU) build --profile=freestanding --target=arm64-none --cfg=release --cfg=profile_mobile -o $@ $(ARM64_RELEASE_XU_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

build/arm64/arm64_mobile_release.img: build/arm64/arm64_mobile_release.elf scripts/mkarm64img.py | build/arm64
	$(PYTHON) scripts/mkarm64img.py build/arm64/arm64_mobile_release.elf $@

EFI_A64_CFLAGS := -ffreestanding -fno-stack-protector -fPIE -mno-outline-atomics -mgeneral-regs-only -fno-tree-loop-distribute-patterns -O2 -Wall -Wextra -Werror

build/arm64/crt0_efi.o: arch/arm64/efi/crt0_efi.S | build/arm64
	$(AARCH64_CC) $(EFI_A64_CFLAGS) -c $< -o $@

build/arm64/bootaa64.o: arch/arm64/efi/bootaa64.c arch/common/efi_boot_ro.h arch/common/xufs_ro.h arch/common/iso9660_ro.h arch/common/inflate_ro.h | build/arm64
	$(AARCH64_CC) $(EFI_A64_CFLAGS) -c $< -o $@

build/arm64/bootaa64.so: arch/arm64/efi/efi.lds build/arm64/crt0_efi.o build/arm64/bootaa64.o | build/arm64
	$(AARCH64_LD) -T arch/arm64/efi/efi.lds -shared -Bsymbolic --no-undefined -nostdlib -znocombreloc build/arm64/crt0_efi.o build/arm64/bootaa64.o -o $@

build/arm64/BOOTAA64.EFI: build/arm64/bootaa64.so | build/arm64
	$(AARCH64_OBJCOPY) -O binary $< $@

iso-arm64: build/arm64/BOOTAA64.EFI build/arm64/arm64.img build/arm64/arm64_release.img build/arm64/arm64_mobile_release.img build/arm64/disk.img
	$(PYTHON) scripts/package_images.py --arch arm64-iso --version "v$$(python3 -c 'import re; print(re.search(r"^version:\s*!ver\s+(\S+)", open("xu.xun", encoding="utf-8").read(), re.M).group(1))')" --out-dir dist

check-arm64: build/arm64/gen_xex_arm64.xu
	$(XU) check --target=xuos-arm64 $(DRV_RNG_XU_SRCS)
	$(XU) check --target=arm64-none $(ARM64_XU_SRCS)
	$(XU) check --target=arm64-none --cfg=release $(ARM64_RELEASE_XU_SRCS)
	$(XU) check --target=arm64-none --cfg=release --cfg=profile_mobile $(ARM64_RELEASE_XU_SRCS)
	$(XU) check --target=xuos-arm64 apps/arm64_xex/main.xu
	$(XU) check --target=xuos-arm64 apps/native/main.xu apps/native/sys_arm64.xu
	$(XU) check --target=xuos-arm64 $(HOSTED_APP_SRCS)
	$(XU) check --target=xuos-arm64 apps/desktop
ifeq ($(WITH_HORIZON),1)
	@test -f "$(BROWSER_DIR)/xu.xun" || (echo "Missing Horizon repo at $(BROWSER_DIR); set HORIZON_ROOT=..." && exit 1)
	$(XU) check --target=xuos-arm64 $(BROWSER_DIR)
endif
	$(XU) check --target=xuos-arm64 apps/scope
ifeq ($(WITH_FORGE),1)
	@test -f "$(FORGE_DIR)/xu.xun" || (echo "Missing Forge repo at $(FORGE_DIR); set FORGE_ROOT=..." && exit 1)
	$(XU) check --target=xuos-arm64 $(FORGE_DIR)
endif
ifeq ($(WITH_PROMPT),1)
	@test -f "$(PROMPT_DIR)/xu.xun" || (echo "Missing Prompt repo at $(PROMPT_DIR); set PROMPT_ROOT=..." && exit 1)
	$(XU) check --target=xuos-arm64 $(PROMPT_DIR)
endif
ifeq ($(WITH_FOLIO),1)
	@test -f "$(FOLIO_DIR)/xu.xun" || (echo "Missing Folio repo at $(FOLIO_DIR); set FOLIO_ROOT=..." && exit 1)
	$(XU) check --target=xuos-arm64 $(FOLIO_DIR)
endif
ifeq ($(WITH_ASSETS),1)
	@test -f "$(ASSETS_APP_DIR)/xu.xun" || (echo "Missing Assets repo at $(ASSETS_APP_DIR); set XU_ASSETS_ROOT=..." && exit 1)
	$(XU) check --target=xuos-arm64 $(ASSETS_APP_DIR)
endif
	$(XU) check --target=xuos-arm64 apps/atelier
	$(XU) check --target=xuos-arm64 apps/hallmark
	$(XU) check --target=xuos-arm64 apps/installer
	$(XU) check --lib --target=xuos-arm64 compositor/protocol.xu compositor/layout.xu compositor/displayd.xu compositor/displayd_client_xuos.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-arm64 services/displayd
	$(XU) check --lib --target=xuos-arm64 sysd/protocol.xu sysd/policy.xu sysd/runtime.xu sysd/daemon.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-arm64 services/herald
	$(XU) check --target=xuos-arm64 services/lifecycled
	$(XU) check --target=xuos-arm64 services/powerd
	$(XU) check --target=xuos-arm64 services/portald
	$(XU) check --lib --target=xuos-arm64 xunp/protocol.xu xunp/frontend.xu xunp/transport.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-arm64 pkg/crypto.xu pkg/protocol.xu pkg/runtime.xu pkg/ota.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-arm64 netstack/protocol.xu netstack/wire.xu netstack/crypto_tunnel.xu netstack/tls13.xu netstack/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --lib --target=xuos-arm64 audio/protocol.xu audio/mixer.xu audio/runtime.xu $(SYS_PKG_SRCS)
	$(XU) check --target=xuos-arm64 services/xunpd
	$(XU) check --target=xuos-arm64 services/pkgd
	$(XU) check --target=xuos-arm64 services/netd
	$(XU) check --target=xuos-arm64 services/audiod
	$(XU) check --target=xuos-arm64 services/secagentd
	$(XU) check --target=xuos-arm64 services/keychaind
	$(XU) check --target=xuos-arm64 shells/mobile
	$(XU) check --target=xuos-arm64 shells/embedded

qemu-arm64: build/arm64/arm64.img build/arm64/disk.img build/nvme.img build/sata.img
	$(QEMU_AARCH64) $(ARM64_ACCEL) -M virt -global virtio-mmio.force-legacy=false -m 512M -smp 2 -kernel build/arm64/arm64.img -append shell -drive file=build/arm64/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-device,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=hd1 -device virtio-blk-device,drive=hd1 -drive file=build/sata.img,if=none,format=raw,id=hd2 -device virtio-blk-device,drive=hd2 -device virtio-rng-device -netdev user,id=n0 -device virtio-net-device,netdev=n0 -serial stdio -display none -monitor none -no-reboot

gui-arm64: build/arm64/arm64.img build/arm64/disk.img build/nvme.img build/sata.img
	$(QEMU_AARCH64) $(ARM64_ACCEL) -M virt -global virtio-mmio.force-legacy=false -m 512M -smp 2 -kernel build/arm64/arm64.img -append ui -drive file=build/arm64/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-device,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=hd1 -device virtio-blk-device,drive=hd1 -drive file=build/sata.img,if=none,format=raw,id=hd2 -device virtio-blk-device,drive=hd2 -device virtio-gpu-device,xres=1280,yres=800 -device virtio-keyboard-device -device virtio-tablet-device -device virtio-rng-device -netdev user,id=n0 -device virtio-net-device,netdev=n0 -display cocoa,show-cursor=off -serial stdio -monitor none -no-reboot

verify-arm64: build/arm64/arm64.elf build/arm64/arm64.img build/arm64/disk.img build/nvme.img build/sata.img build/arm64/libxudf_arm64.a $(ARM64_XEX_BINS)
	WITH_HORIZON=$(WITH_HORIZON) WITH_FORGE=$(WITH_FORGE) WITH_PROMPT=$(WITH_PROMPT) WITH_FOLIO=$(WITH_FOLIO) WITH_ASSETS=$(WITH_ASSETS) XU_ASSETS_ROOT=$(XU_ASSETS_ROOT) $(PYTHON) scripts/verify_arm64.py

verify-arm64-release: arm64-release build/arm64/disk.img build/nvme.img build/sata.img
	$(PYTHON) scripts/verify_arm64_release.py

verify-arm64-mobile: arm64-mobile-release build/arm64/disk.img build/nvme.img build/sata.img
	$(PYTHON) scripts/verify_arm64_mobile.py

QEMU_RISCV64 ?= qemu-system-riscv64
RISCV64_COMMON_SHARED_SRCS := $(KERNEL_SHARED_HAL_SRCS) $(KERNEL_DRV_NET) $(KERNEL_DRV_SHARED) $(KERNEL_FS_SRCS) $(KERNEL_NET_SRCS) $(KERNEL_XUCORE_SRCS)
RISCV64_RELEASE_DEPS := $(KERNEL_KCONFIG_SRCS) $(RISCV64_COMMON_SHARED_SRCS) $(KERNEL_CORE_PKG_SRCS)
RISCV64_SHARED_DEPS := $(RISCV64_RELEASE_DEPS) $(DRIVER_SIM_PKG_SRCS) $(KERNEL_SHARED_DIAG_SRCS) $(SURFACE_PKG_SRCS)
RISCV64_PKG_CORE_SRCS := arch/riscv64/hal/uart_mmu.xu arch/riscv64/hal/smp_rv64.xu arch/riscv64/drivers/virtio_rv64.xu arch/riscv64/proc/proc_rv64.xu arch/riscv64/proc/drvhost_rv64.xu arch/riscv64/proc/sched_rv64.xu arch/riscv64/proc/guest_rv64.xu arch/riscv64/shell/shell_rv64.xu
RISCV64_PKG_DIAG_SRCS := arch/riscv64/shell/diag_rv64.xu
RISCV64_PKG_STUB_SRCS := arch/riscv64/shell/diag_stub_rv64.xu
RISCV64_XU_SRCS := arch/riscv64/main.xu
RISCV64_RELEASE_XU_SRCS := arch/riscv64/main.xu

.PHONY: riscv64 riscv64-release check-riscv64 qemu-riscv64 verify-riscv64 verify-riscv64-release

build/riscv64:
	mkdir -p $@

riscv64: build/riscv64/riscv64.elf

riscv64-release: build/riscv64/riscv64_release.elf

build/riscv64/linux_app_rv64: userprog/guest_cli.xu | build/riscv64 $(wildcard $(XU))
	$(XU) build --target=linux-riscv64 userprog/guest_cli.xu -o $@

build/riscv64/xucore_native_rv64.xex: apps/native/main.xu apps/native/sys_rv64.xu scripts/pack_xex_rv64.py scripts/xuos_sign.py | build/riscv64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(PYTHON) scripts/pack_xex_rv64.py --xu $(XU) -o $@ apps/native/main.xu apps/native/sys_rv64.xu
	$(PYTHON) scripts/xuos_sign.py sign-xex $@
	$(PYTHON) scripts/xuos_sign.py gen-pkg-fixtures $@ bin/main-riscv64.xex $@.pkgfix

RV64_XAPP_COMMON := userprog/rv64_xapps/common_rv64.xu
build/riscv64/xuherald_rv64.xex: $(RV64_XAPP_COMMON) userprog/rv64_xapps/herald_rv64.xu scripts/pack_xex_rv64.py scripts/xuos_sign.py | build/riscv64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(PYTHON) scripts/pack_xex_rv64.py --xu $(XU) -o $@ $(RV64_XAPP_COMMON) userprog/rv64_xapps/herald_rv64.xu
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/riscv64/xuapp_stub_rv64.xex: $(RV64_XAPP_COMMON) userprog/rv64_xapps/app_stub_rv64.xu scripts/pack_xex_rv64.py scripts/xuos_sign.py | build/riscv64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(PYTHON) scripts/pack_xex_rv64.py --xu $(XU) -o $@ $(RV64_XAPP_COMMON) userprog/rv64_xapps/app_stub_rv64.xu
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

RV64_DAEMON_NAMES := powerd portald lifecycled displayd xunpd pkgd netd audiod secagentd keychaind
RV64_DAEMON_XEX := $(patsubst %,build/riscv64/xu%_rv64.xex,$(RV64_DAEMON_NAMES))

build/riscv64/xu%_rv64.xex: $(RV64_XAPP_COMMON) userprog/rv64_xapps/daemon_rv64.xu userprog/rv64_xapps/cfg_%.xu scripts/pack_xex_rv64.py scripts/xuos_sign.py | build/riscv64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(PYTHON) scripts/pack_xex_rv64.py --xu $(XU) -o $@ $(RV64_XAPP_COMMON) userprog/rv64_xapps/daemon_rv64.xu userprog/rv64_xapps/cfg_$*.xu
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

build/riscv64/xudrv_rng_rv64.xex: $(DRV_RNG_XU_SRCS) scripts/pack_xex_rv64.py scripts/xuos_sign.py | build/riscv64 $(wildcard $(XU)) $(HOST_SIGNER_BIN)
	$(PYTHON) scripts/pack_xex_rv64.py --xu $(XU) --entry __xu_start -o $@ $(DRV_RNG_XU_SRCS)
	$(PYTHON) scripts/xuos_sign.py sign-xex $@

RV64_ALL_XEX := build/riscv64/xucore_native_rv64.xex build/riscv64/xudrv_rng_rv64.xex build/riscv64/xuherald_rv64.xex build/riscv64/xuapp_stub_rv64.xex $(RV64_DAEMON_XEX)

build/riscv64/disk.img: build/riscv64/linux_app_rv64 $(RV64_ALL_XEX) $(XU_ASSETS_DEPS) apps/drv_rng_xu/manifest.xun apps/native/manifest.xun apps/hosted/manifest.xun apps/desktop/manifest.xun apps/scope/manifest.xun $(RV64_FORGE_MANIFEST) $(RV64_PROMPT_MANIFEST) $(RV64_FOLIO_MANIFEST) $(RV64_ASSETS_MANIFEST) apps/atelier/manifest.xun apps/hallmark/manifest.xun apps/installer/manifest.xun services/displayd/manifest.xun services/herald/manifest.xun services/lifecycled/manifest.xun services/powerd/manifest.xun services/portald/manifest.xun services/xunpd/manifest.xun services/pkgd/manifest.xun services/netd/manifest.xun services/audiod/manifest.xun services/secagentd/manifest.xun services/keychaind/manifest.xun shells/mobile/manifest.xun shells/embedded/manifest.xun scripts/mkdisk.py | build/riscv64
	$(PYTHON) scripts/mkdisk.py build/riscv64/disk.img \
		/bin/linux_app_rv64=build/riscv64/linux_app_rv64 \
		/bin/xudrv_rng.xex=build/riscv64/xudrv_rng_rv64.xex \
		/apps/XuDrvRng.xapp/manifest.xun=apps/drv_rng_xu/manifest.xun \
		/apps/XuDrvRng.xapp/bin/main-riscv64.xex=build/riscv64/xudrv_rng_rv64.xex \
		/bin/xucore_native.xex=build/riscv64/xucore_native_rv64.xex \
		/apps/XuNative.xapp/manifest.xun=apps/native/manifest.xun \
		/apps/XuNative.xapp/bin/main-riscv64.xex=build/riscv64/xucore_native_rv64.xex \
		/apps/XuHosted.xapp/manifest.xun=apps/hosted/manifest.xun \
		/apps/XuHosted.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuDesktop.xapp/manifest.xun=apps/desktop/manifest.xun \
		/apps/XuDesktop.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuScope.xapp/manifest.xun=apps/scope/manifest.xun \
		/apps/XuScope.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		$(RV64_FORGE_DISK_ARGS) \
		$(RV64_PROMPT_DISK_ARGS) \
		$(RV64_FOLIO_DISK_ARGS) \
		$(RV64_ASSETS_DISK_ARGS) \
		/apps/XuAtelier.xapp/manifest.xun=apps/atelier/manifest.xun \
		/apps/XuAtelier.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuHallmark.xapp/manifest.xun=apps/hallmark/manifest.xun \
		/apps/XuHallmark.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuInstaller.xapp/manifest.xun=apps/installer/manifest.xun \
		/apps/XuInstaller.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuHerald.xapp/manifest.xun=services/herald/manifest.xun \
		/apps/XuHerald.xapp/bin/main-riscv64.xex=build/riscv64/xuherald_rv64.xex \
		/apps/XuPowerD.xapp/manifest.xun=services/powerd/manifest.xun \
		/apps/XuPowerD.xapp/bin/main-riscv64.xex=build/riscv64/xupowerd_rv64.xex \
		/apps/XuPortalD.xapp/manifest.xun=services/portald/manifest.xun \
		/apps/XuPortalD.xapp/bin/main-riscv64.xex=build/riscv64/xuportald_rv64.xex \
		/apps/XuLifecycleD.xapp/manifest.xun=services/lifecycled/manifest.xun \
		/apps/XuLifecycleD.xapp/bin/main-riscv64.xex=build/riscv64/xulifecycled_rv64.xex \
		/apps/XuDisplayD.xapp/manifest.xun=services/displayd/manifest.xun \
		/apps/XuDisplayD.xapp/bin/main-riscv64.xex=build/riscv64/xudisplayd_rv64.xex \
		/apps/XuXunpD.xapp/manifest.xun=services/xunpd/manifest.xun \
		/apps/XuXunpD.xapp/bin/main-riscv64.xex=build/riscv64/xuxunpd_rv64.xex \
		/apps/XuPkgD.xapp/manifest.xun=services/pkgd/manifest.xun \
		/apps/XuPkgD.xapp/bin/main-riscv64.xex=build/riscv64/xupkgd_rv64.xex \
		/apps/XuNetD.xapp/manifest.xun=services/netd/manifest.xun \
		/apps/XuNetD.xapp/bin/main-riscv64.xex=build/riscv64/xunetd_rv64.xex \
		/apps/XuAudioD.xapp/manifest.xun=services/audiod/manifest.xun \
		/apps/XuAudioD.xapp/bin/main-riscv64.xex=build/riscv64/xuaudiod_rv64.xex \
		/apps/XuSecAgentD.xapp/manifest.xun=services/secagentd/manifest.xun \
		/apps/XuSecAgentD.xapp/bin/main-riscv64.xex=build/riscv64/xusecagentd_rv64.xex \
		/apps/XuKeychainD.xapp/manifest.xun=services/keychaind/manifest.xun \
		/apps/XuKeychainD.xapp/bin/main-riscv64.xex=build/riscv64/xukeychaind_rv64.xex \
		/apps/XuMobile.xapp/manifest.xun=shells/mobile/manifest.xun \
		/apps/XuMobile.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		/apps/XuEmbedded.xapp/manifest.xun=shells/embedded/manifest.xun \
		/apps/XuEmbedded.xapp/bin/main-riscv64.xex=build/riscv64/xuapp_stub_rv64.xex \
		$(XU_ASSETS_DISK_ARGS)

build/riscv64/riscv64.elf: $(RISCV64_XU_SRCS) $(RISCV64_PKG_CORE_SRCS) $(RISCV64_PKG_DIAG_SRCS) $(RISCV64_SHARED_DEPS) | build/riscv64 $(wildcard $(XU))
	$(XU) build --profile=freestanding --target=riscv64-none --base-addr=0x80200000 -o $@ $(RISCV64_XU_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

build/riscv64/riscv64_release.elf: $(RISCV64_RELEASE_XU_SRCS) $(RISCV64_PKG_CORE_SRCS) $(RISCV64_PKG_STUB_SRCS) $(RISCV64_RELEASE_DEPS) | build/riscv64 $(wildcard $(XU))
	XU_SYMMAP=build/riscv64/riscv64_release.symmap $(XU) build --profile=freestanding --target=riscv64-none --base-addr=0x80200000 --cfg=release -o $@ $(RISCV64_RELEASE_XU_SRCS)
	$(PYTHON) scripts/trim_elf_bss.py $@

check-riscv64:
	$(XU) check --target=riscv64-none $(DRV_RNG_XU_SRCS)
	$(XU) check --target=riscv64-none $(RISCV64_XU_SRCS)
	$(XU) check --target=riscv64-none --cfg=release $(RISCV64_RELEASE_XU_SRCS)
	$(XU) check --target=riscv64-none apps/native/main.xu apps/native/sys_rv64.xu
	$(XU) check --target=riscv64-none $(RV64_XAPP_COMMON) userprog/rv64_xapps/herald_rv64.xu
	$(XU) check --target=riscv64-none $(RV64_XAPP_COMMON) userprog/rv64_xapps/daemon_rv64.xu userprog/rv64_xapps/cfg_powerd.xu
	$(XU) check --target=linux-riscv64 userprog/guest_cli.xu

qemu-riscv64: build/riscv64/riscv64.elf build/riscv64/disk.img build/nvme.img build/sata.img
	$(QEMU_RISCV64) -M virt -global virtio-mmio.force-legacy=false -bios default -m 256M -smp 2 -kernel build/riscv64/riscv64.elf -drive file=build/riscv64/disk.img,if=none,format=raw,id=hd0 -device virtio-blk-device,drive=hd0 -drive file=build/nvme.img,if=none,format=raw,id=hd1 -device virtio-blk-device,drive=hd1 -drive file=build/sata.img,if=none,format=raw,id=hd2 -device virtio-blk-device,drive=hd2 -device virtio-gpu-device,xres=1280,yres=800 -device virtio-rng-device -netdev user,id=n0 -device virtio-net-device,netdev=n0 -serial stdio -display none -monitor none -no-reboot

verify-riscv64: build/riscv64/riscv64.elf build/riscv64/disk.img build/nvme.img build/sata.img
	$(PYTHON) scripts/verify_riscv64.py

verify-riscv64-release: build/riscv64/riscv64_release.elf build/riscv64/disk.img build/nvme.img build/sata.img
	$(PYTHON) scripts/verify_riscv64_release.py

.PHONY: verify-scale
verify-scale: build/os.elf build/disk.img arm64 build/arm64/disk.img build/riscv64/riscv64.elf build/riscv64/disk.img
	$(PYTHON) scripts/verify_scale.py

.PHONY: help check-all
help:
	@printf "XuOS Makefile Targets\n\n"
	@printf "Quick Start:\n"
	@printf "  make gui                  Launch x86_64 Lattice Desktop in QEMU\n"
	@printf "  make qemu                 Boot x86_64 interactive serial shell in QEMU\n"
	@printf "  make gui-arm64            Launch ARM64 Lattice Desktop in QEMU\n"
	@printf "  make qemu-riscv64         Boot RISC-V 64 interactive shell in QEMU\n\n"
	@printf "Check & Lint:\n"
	@printf "  make check-all            Run layering/version/literal audits + all 4 arch checks\n"
	@printf "  make check                Typecheck x86_64 kernel, userland libs, apps, and services\n"
	@printf "  make check-arm64          Typecheck ARM64 kernel, userland libs, apps, and services\n"
	@printf "  make check-riscv64        Typecheck RISC-V 64 kernel and RV64 xapp cluster\n"
	@printf "  make check-esp32p4        Typecheck ESP32-P4 embedded kernel\n\n"
	@printf "Multi-Arch QEMU Verification:\n"
	@printf "  make verify               Run x86_64 60-subsystem + desktop/app smoke suite\n"
	@printf "  make verify-release       Verify stripped x86_64 release kernel\n"
	@printf "  make verify-arm64         Run ARM64 full verification suite\n"
	@printf "  make verify-arm64-release Verify stripped ARM64 release kernel\n"
	@printf "  make verify-arm64-mobile  Verify ARM64 mobile profile release kernel\n"
	@printf "  make verify-riscv64       Run RISC-V 64 full verification suite\n"
	@printf "  make verify-riscv64-release Verify stripped RISC-V 64 release kernel\n"
	@printf "  make verify-embedded      Verify RV32 virt and Cortex-M4 AN386 targets\n"
	@printf "  make verify-installer     Verify UEFI/BIOS OS installer end-to-end\n"
	@printf "  make verify-scale         Verify multi-core/high-mem/large-disk/4K scale suite\n\n"
	@printf "Release & Media:\n"
	@printf "  make release              Build stripped x86_64 release ELF\n"
	@printf "  make iso                  Build x86_64 bootable installer ISO\n"
	@printf "  make iso-arm64            Build ARM64 bootable installer ISO\n"
	@printf "  make site                 Build static docs site -> site/dist\n"
	@printf "  make clean                Remove build artifacts\n\n"
	@printf "Flags:\n"
	@printf "  WITH_HORIZON=0|1          Include Horizon browser (default: auto-detect ../horizon)\n"
	@printf "  WITH_FORGE=0|1            Include Forge editor (default: auto-detect ../forge)\n"
	@printf "  WITH_PROMPT=0|1           Include Prompt terminal (default: auto-detect ../prompt)\n"
	@printf "  WITH_FOLIO=0|1            Include Folio file explorer (default: auto-detect ../folio)\n"
	@printf "  XU_ASSETS_ROOT=...        Shared assets root (default: ../assets)\n"
	@printf "  WITH_XU=0|1               Pack /bin/xu toolchain (default: auto-detect ../xu)\n"
	@printf "  XEX_BUILD_FLAGS=...       Override .xex build flags (default: --size-aggressive --strip)\n"

check-all:
	$(PYTHON) scripts/check_layering.py && $(PYTHON) scripts/check_versions.py && $(PYTHON) scripts/audit_verify_literals.py --max-literal-hits 0
	$(MAKE) check check-arm64 check-riscv64 check-esp32p4

.PHONY: site site-serve
site:
	python3 $(if $(wildcard ../website/site-kit/build.py),../website/site-kit/build.py,../../ripetap/website/site-kit/build.py) --repo . --output site/dist
site-serve: site
	python3 -m http.server 8090 --bind 127.0.0.1 --directory site/dist
