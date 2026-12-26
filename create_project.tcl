set root [file dirname [file normalize [info script]]]
create_project fruit_ninja [file join $root vivado_project] -part xc7a35tcpg236-1 -force
add_files [glob -directory $root *.v]
add_files -fileset constrs_1 [file join $root Basys3_VGA_MPU.xdc]
set_property top top2 [current_fileset]
update_compile_order -fileset sources_1
