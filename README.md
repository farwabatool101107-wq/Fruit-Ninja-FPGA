# Fruit Ninja FPGA

**Third Prize — DPEC 2026 Showcase | Habib University**

A motion-controlled, FPGA-based fruit-slicing game developed for Digital Logic Design. The game uses a forearm-mounted MPU6050 to move the virtual blade and a physical 3 × 3 infrared sensor grid to trigger slicing gestures. The game logic, sensor processing and VGA graphics are implemented in Verilog on a Digilent Basys 3 FPGA.

Unlike a typical sensor-based project, the MPU6050 communicates **directly with the FPGA through a Verilog I2C master**, with no external microcontroller or Arduino required.

## Features

- Real-time blade positioning using calibrated accelerometer X/Y readings.
- A Verilog-based 100 kHz I2C interface with START/STOP, byte transfers and acknowledgement handling.
- Motion processing using neutral calibration, low-pass filtering, deadband correction and fixed-point scaling.
- Nine IR sensors with synchronization, idle-level learning, debouncing and gesture validation.
- Finite state machine-based menus, levels, gameplay, pause and results.
- Classic, Zen and Arcade game modes, training and blade customization.
- Coordinate-based collision detection, scoring, level objectives and game-over conditions.
- 640 × 480 VGA graphics and on-screen IR sensor status indicators.
- Diagnostic FPGA LEDs for I2C communication, calibration and sample reception.

## System architecture

```mermaid
flowchart LR
    MPU["MPU6050"] -->|I2C SDA/SCL| READER["Verilog I2C reader"]
    READER --> MOTION["Calibration, filter and scaling"]
    MOTION -->|Blade X/Y| GAME["Game FSM and collision logic"]
    IR["3 × 3 IR sensor grid"] --> DETECT["Debounce and gesture detection"]
    DETECT -->|Slice signal| GAME
    BTN["Push buttons"] --> GAME
    GAME --> VGA["VGA graphics and monitor"]
    READER --> LED["Diagnostic LEDs"]
```

Blade positioning and slice detection are independent: a fruit is cut only when a valid slice is active and the blade intersects the fruit.

## Hardware and tools

| Component | Purpose |
| --- | --- |
| Digilent Basys 3 (Artix-7 XC7A35T, 100 MHz) | Digital processing and game logic |
| MPU6050 accelerometer module | Forearm-tilt input |
| 9 IR proximity sensors | Physical gesture detection |
| 3 external active-low push buttons | Menu selection and navigation |
| VGA monitor and cable | Game output |
| Breadboard, wiring and suitable sensor power supply | Hardware interconnection |
| AMD/Xilinx Vivado | Synthesis, implementation and bitstream generation |
| Verilog HDL and XDC | Hardware description and pin constraints |

## Repository structure

```text
Fruit-Ninja-FPGA/
├── README.md               # Project overview and build instructions
├── README.txt              # Original development and calibration notes
├── .gitignore              # Excludes generated Vivado artifacts
├── top.v                   # System integration (top module: top2)
├── mpu_accel_reader.v       # I2C byte master and MPU6050 reader
├── swipe_detector.v        # Tilt calibration, filtering and scaling
├── ir_sensors.v             # 9-sensor debounce and gesture detection
├── button_debounce.v        # Push-button input conditioning
├── fruit_ninja_vga.v        # Game FSM, graphics and game mechanics
├── Basys3_VGA_MPU.xdc       # Basys 3 pin and timing constraints
└── create_project.tcl       # Vivado project creation script
```

All original source files and the Tcl script are kept in the same directory so the project creation script can locate them.

## Getting started

1. Clone or download this repository and extract it if necessary.
2. Open Vivado.
3. In the Tcl Console, change directory to this repository (replace the example path with your own):

   ```tcl
   cd {C:/path/to/Fruit-Ninja-FPGA}
   source create_project.tcl
   ```

   Alternatively, create an RTL project for part `xc7a35tcpg236-1`, add all six Verilog files and the XDC constraints, then set `top2` as the top module.
4. Run synthesis, implementation and bitstream generation.
5. Connect the hardware according to the pin assignments below and program the Basys 3 through Hardware Manager.
6. Keep the MPU6050 still in its comfortable neutral position and leave all IR sensors clear during startup calibration. Tilt the forearm to steer the blade.

### Hardware connections

The following connections are taken from the included XDC and original project notes.

| Signal | Basys 3 connector |
| --- | --- |
| MPU6050 SDA | JA3 (FPGA pin J2) |
| MPU6050 SCL | JA2 (FPGA pin L2) |
| IR A00, A01, A02 | JB1, JB2, JB3 |
| IR A10, A11, A12 | JB4, JB7, JB8 |
| IR A20, A21, A22 | JB9, JB10, JA1 |
| Center / next button | JA7 |
| Up / select button | JA8 |
| Down / back button | JA9 |
| Display | Onboard VGA port |

Use a common ground and ensure that **all FPGA input signals and I2C pull-ups are compatible with 3.3 V logic**. If the IR modules require an external 5 V supply, verify that their outputs are 3.3 V-safe before connecting them to the FPGA. Do not connect a 5 V logic output directly to a Basys 3 input.

### Gameplay controls

- **Tilt the MPU6050:** position the virtual blade.
- **Sweep across the IR grid:** activate a slice when two distinct sensors in an accepted combination trigger within the configured 300 ms window; the slice signal is held for approximately 200 ms.
- **Center:** cycle through menu choices.
- **Up:** select a choice; toggle pause/resume during gameplay.
- **Down:** back or exit confirmation, depending on the current state.

## Engineering challenges

- **Direct FPGA-to-sensor communication:** implementing I2C timing and byte-level read/write operations in Verilog without a microcontroller library.
- **Long-wire I2C reliability:** the MPU6050 responded over short wires but communication became unreliable over longer connections, requiring investigation of pull-up resistance, wiring and signal integrity.
- **Motion stability:** computing a neutral calibration position and tuning sensitivity, filtering and deadband to reduce unintended cursor movement.
- **IR gesture recognition:** differentiating deliberate swipes from single-sensor triggers and unstable inputs using debouncing, timing and invalid-pair filtering.
- **Real-time integration:** coordinating moving fruits, blade position, collision checks, game state and VGA pixel generation in concurrent digital hardware.

This archive includes the existing lower-sensitivity forearm configuration. The MPU6050 measures tilt relative to neutral; it does not measure absolute hand position. Consult the preserved `README.txt` for original configuration notes.

## Team

- Farwa Batool
- Huzaifa Atta
- Muhammad Waqas Ali
- Shiza Ahmed

Developed as a university Digital Logic Design project and awarded third place at the DPEC 2026 Showcase.

## Project status

The Verilog, XDC and Tcl files in this package are preserved from the supplied project archive. This GitHub packaging update does not modify the HDL or pin assignments, and no new synthesis or hardware validation has been performed as part of repackaging.

## Contributors

- [Farwa Batool](https://github.com/USERNAME)
- [Huzaifa Atta](https://github.com/USERNAME)
- [Muhammad Waqas Ali](https://github.com/USERNAME)
- [Shiza Ahmed](https://github.com/USERNAME)
