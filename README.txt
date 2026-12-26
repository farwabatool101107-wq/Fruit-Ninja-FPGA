FRUIT NINJA V21 - nine IR sensor integration
Top: top2. FPGA: xc7a35tcpg236-1 (Basys 3).
Use create_project.tcl or add all .v files and Basys3_VGA_MPU.xdc manually.
IMPORTANT: JA1 is now IR A22. Physically move MPU SDA from JA1 to JA3 (J2).
MPU SCL stays JA2 (L2). Buttons stay JA7 CENTER, JA8 UP, JA9 DOWN.
IR A00..A22 (row-major): JB1 JB2 JB3 JB4 JB7 JB8 JB9 JB10 JA1.
Use common GND, external 5V sensor power and verified 3.3V-safe signals.
Keep all sensors clear and MPU still during startup calibration.
Imported exact diagnostic grid_ir_debounce and ir_grid_swipe modules,
including AUTO_RELEARN=0, 300 ms window, 200 ms slice hold, invalid pair blacklist.
No designated starting sensor, adjacency rule or direction tracking.
Nine green/gray indicator cells are shown in the original gameplay footer.
All other gameplay, menus, cursor, MPU processing and button logic are unchanged.
Source-level checks only; Vivado synthesis, implementation and hardware unverified.

FOREARM AXIS FIX
Replace top.v, mpu_accel_reader.v and fruit_ninja_vga.v together.
No pin or IR changes. Top module remains top2.
Only the accelerometer X/Y registers are read, in a four-byte burst.
Current axis setting: SWAP_XY=1, INVERT_X=0, INVERT_Y=0.
If left/right is reversed, toggle INVERT_X. If up/down is reversed,
toggle INVERT_Y. If horizontal and vertical movements are exchanged,
toggle SWAP_XY. Rebuild the bitstream after a setting change.
Mount the sensor rigidly on the forearm and keep still at a comfortable
neutral position during startup. Tilt the forearm to move the blade.
Pure translation with no orientation change is not position tracking.
Blade interpolation now covers half the remaining distance per frame
and snaps within three pixels. Fruit motion and game logic are unchanged.
Source comparisons and arithmetic reference checks only; Vivado and
physical hardware have not been tested.

LOWER-SENSITIVITY / VERTICAL DIRECTION UPDATE
Only top.v needs to be replaced if you already use Forearm_Axis_Fix.zip.
- SCALE_X: 120 -> 240; SCALE_Y: 140 -> 280 (approximately half the
  previous position gain before saturation).
- FILTER_SHIFT: 1 -> 2 (each new sample contributes 1/4 instead of 1/2).
- DEADBAND: 160 -> 320 counts (less movement near neutral).
- INVERT_Y: 1 -> 0 to reverse the reported upside-down cursor movement.
  SWAP_XY and INVERT_X are unchanged.
- Accelerometer only; all FPGA pin assignments, IR sensors, blade
  rendering and gameplay are unchanged.
Hold the forearm still at neutral at startup. Rebuild the bitstream in
Vivado with top2 selected. If still too sensitive, increase SCALE_X/Y;
if edge-to-edge travel requires too much tilt, decrease them slightly.
The settings were checked against the fixed-point arithmetic; physical
orientation and Vivado synthesis still need verification on the board.
