# =============================================================================
# build_sw.tcl -- Vitis 2023.1 裸机固件构建（MicroBlaze standalone）
# -----------------------------------------------------------------------------
# 用法：
#   D:\vavido\Vitis\2023.1\bin\xsct.bat <本文件>
# 前置：out/prj17_mb_ctrl.xsa 已由 export_xsa.tcl 生成
# 产出：fw/build/prj17_ctrl/Debug/prj17_ctrl.elf
# 标记行：SW_START / SW_PLATFORM_OK / SW_APP_OK / SW_OK <elf>
# =============================================================================
set script_dir [file normalize [file dirname [info script]]]
set prj_root   [file normalize [file join $script_dir ..]]
set xsa        [file join $prj_root out prj17_mb_ctrl.xsa]
set ws         [file join $prj_root fw build]
set src_dir    [file join $prj_root fw src]

puts "SW_START [clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S}]"
if {![file exists $xsa]} {
    puts "SW_FAILED xsa missing: $xsa"
    exit 1
}
file mkdir $ws
cd $ws

# 幂等：清掉旧平台/应用（保留源码）
foreach d {prj17_plat prj17_ctrl} {
    if {[file exists [file join $ws $d]]} {
        file delete -force [file join $ws $d]
    }
}

if {[catch {
    platform create -name prj17_plat -hw $xsa -proc microblaze_0 \
        -os standalone -out $ws -no-boot-bsp
} err]} {
    puts "SW_PLATFORM_CREATE_FAILED $err"
    exit 1
}
if {[catch {platform generate} err]} {
    puts "SW_PLATFORM_GEN_FAILED $err"
    exit 1
}
puts "SW_PLATFORM_OK"

if {[catch {
    app create -name prj17_ctrl -platform prj17_plat -domain {standalone_domain} \
        -template {Empty Application(C)} -out $ws
} err]} {
    puts "SW_APP_CREATE_FAILED $err"
    exit 1
}
puts "SW_APP_OK"

foreach f [glob -nocomplain [file join $src_dir *.c] [file join $src_dir *.h]] {
    file copy -force $f [file join $ws prj17_ctrl src]
    puts "SW_SRC_COPIED [file tail $f]"
}

if {[catch {app build -name prj17_ctrl} err]} {
    puts "SW_BUILD_FAILED $err"
    exit 1
}

set elf [file join $ws prj17_ctrl Debug prj17_ctrl.elf]
if {![file exists $elf]} {
    puts "SW_FAILED elf not found: $elf"
    exit 1
}
puts "SW_OK $elf"
puts "SW_ELF_BYTES [file size $elf]"
exit 0
