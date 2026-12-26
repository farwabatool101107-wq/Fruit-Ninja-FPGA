`timescale 1ns / 1ps
`default_nettype none

module top2(
    input wire clk,
    inout wire sda,
    inout wire scl,
    input wire [8:0] ir,
    input wire btn_center, btn_up, btn_down,         // external active-low menu buttons
    output wire [7:0] led,        // debug LEDs
    output wire [3:0] vgaRed,
    output wire [3:0] vgaGreen,
    output wire [3:0] vgaBlue,
    output wire Hsync,
    output wire Vsync
);
    // ---- change these if your hardware behaves the other way round ----
    localparam SWAP_XY  = 1;        // 1: screen X uses sensor Y, screen Y uses sensor X
    localparam INVERT_X = 0;        // 1: flip left/right tilt
    localparam INVERT_Y = 0;        // 1: flip up/down tilt

    reg [7:0] startup = 0;
    always @(posedge clk)
        if (startup != 8'hFF) startup <= startup + 1'b1;
    wire reset = (startup != 8'hFF);

    wire connected, sample_valid;
    wire signed [15:0] ax, ay;
    wire [7:0] whoami;
    wire [3:0] error_code;

    mpu_accel_reader reader (
        .clk(clk), .reset(reset), .sda(sda), .scl(scl),
        .connected(connected), .sample_valid(sample_valid), .ax(ax), .ay(ay),
        .gx(), .gy(), .whoami(whoami), .error_code(error_code)
    );

    // Remap accelerometer axes BEFORE the existing neutral calibration.
    wire signed [15:0] motion_x = SWAP_XY ? ay : ax;
    wire signed [15:0] motion_y = SWAP_XY ? ax : ay;
    wire [6:0] x_value, y_value;
    wire calibrated;

    swipe_detector #(
        // Larger scale values mean less cursor movement for the same tilt.
        .SCALE_X(240), .SCALE_Y(280), .FILTER_SHIFT(2), .DEADBAND(320),
        .INVERT_X(INVERT_X), .INVERT_Y(INVERT_Y)
    ) motion (
        .clk(clk), .reset(reset || !connected), .sample_valid(sample_valid),
        .ax(motion_x), .ay(motion_y), .x_value(x_value), .y_value(y_value),
        .calibrated(calibrated)
    );

    // Exact nine-sensor detector from the uploaded grid test.
    wire [8:0] ir_active;
    wire slice_ir;
    ir_grid_swipe slicer (
        .clk(clk), .reset(reset), .raw(ir), .active(ir_active),
        .slice(slice_ir), .status()
    );

    // DEBUG LEDs (IR sensors are shown on the VGA boxes instead)
    reg [26:0] beat = 0;
    reg [9:0] scnt = 0;
    always @(posedge clk) begin
        beat <= beat + 1'b1;
        if (sample_valid) scnt <= scnt + 1'b1;
    end

    assign led[0] = sda;                 // should be ON when idle (pull-up working)
    assign led[1] = scl;                 // should be ON when idle
    assign led[2] = (error_code != 0);   // ON = MPU is NOT acknowledging
    assign led[3] = (whoami != 0);       // ON = MPU answered WHO_AM_I
    assign led[4] = calibrated;
    assign led[5] = scnt[7];             // blinks while samples are arriving
    assign led[6] = connected;
    assign led[7] = beat[26];            // FPGA alive heartbeat

    wire center_press, up_press, down_press;
    button_debounce bc(clk, reset, btn_center, center_press);
    button_debounce bu(clk, reset, btn_up, up_press);
    button_debounce bd(clk, reset, btn_down, down_press);
    fruit_ninja_vga game (
        .clk(clk), .reset(reset),
        .ready(connected && calibrated),
        .x_value(x_value), .y_value(y_value),
        .ir(ir_active), .slice_req(slice_ir), .center_press(center_press), .up_press(up_press), .down_press(down_press),
        .vgaRed(vgaRed), .vgaGreen(vgaGreen), .vgaBlue(vgaBlue),
        .Hsync(Hsync), .Vsync(Vsync)
    );
endmodule
`default_nettype wire
