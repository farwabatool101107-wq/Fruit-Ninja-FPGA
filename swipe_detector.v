`timescale 1ns / 1ps
`default_nettype none
// Tilt (accelerometer gravity vector) -> x_value/y_value, 0..100, 50 = flat.
// Pipelined so every register-to-register path is short (100 MHz timing).
module swipe_detector #(
    parameter SCALE_X = 160, SCALE_Y = 200,   // raw counts per step
    parameter FILTER_SHIFT = 2,
    parameter DEADBAND = 100,
    parameter INVERT_X = 0, INVERT_Y = 0
) (
    input wire clk, reset, sample_valid,
    input wire signed [15:0] ax, ay,
    output reg [6:0] x_value, y_value,
    output reg calibrated
);
    localparam signed [17:0] RX = 65536 / SCALE_X;
    localparam signed [17:0] RY = 65536 / SCALE_Y;

    reg [5:0] cal_cnt;
    reg signed [23:0] sum_x, sum_y;
    reg signed [15:0] off_x, off_y, fx, fy;
    wire signed [16:0] ex = ax - fx;
    wire signed [16:0] ey = ay - fy;
    wire signed [23:0] fin_x = sum_x + ax;
    wire signed [23:0] fin_y = sum_y + ay;

    reg [2:0] pipe;                       // 1 = filtered, 2 = diff, 3 = product
    reg signed [16:0] dxr, dyr;
    reg signed [28:0] mx, my;
    wire signed [16:0] rawx = fx - off_x;
    wire signed [16:0] rawy = fy - off_y;
    wire signed [28:0] sx = mx >>> 16;
    wire signed [28:0] sy = my >>> 16;
    wire signed [28:0] vxx = (INVERT_X ? -sx : sx) + 29'sd50;
    wire signed [28:0] vyy = (INVERT_Y ? -sy : sy) + 29'sd50;

    always @(posedge clk) begin
        if (reset) begin
            cal_cnt <= 0; sum_x <= 0; sum_y <= 0; calibrated <= 0; pipe <= 0;
            off_x <= 0; off_y <= 0; fx <= 0; fy <= 0; dxr <= 0; dyr <= 0; mx <= 0; my <= 0;
            x_value <= 7'd50; y_value <= 7'd50;
        end else begin
            pipe <= {pipe[1:0], 1'b0};
            if (sample_valid) begin
                if (!calibrated) begin
                    sum_x <= fin_x; sum_y <= fin_y;
                    cal_cnt <= cal_cnt + 1'b1;
                    if (cal_cnt == 6'd31) begin
                        off_x <= fin_x >>> 5; off_y <= fin_y >>> 5;
                        fx <= fin_x >>> 5;    fy <= fin_y >>> 5;
                        calibrated <= 1'b1;
                    end
                end else begin
                    fx <= fx + (ex >>> FILTER_SHIFT);
                    fy <= fy + (ey >>> FILTER_SHIFT);
                    pipe[0] <= 1'b1;
                end
            end
            if (pipe[0]) begin            // stage 2: offset + deadband
                dxr <= (rawx < DEADBAND && rawx > -DEADBAND) ? 17'sd0 : rawx;
                dyr <= (rawy < DEADBAND && rawy > -DEADBAND) ? 17'sd0 : rawy;
            end
            if (pipe[1]) begin            // stage 3: scale (DSP multiply)
                mx <= dxr * RX;
                my <= dyr * RY;
            end
            if (pipe[2]) begin            // stage 4: clamp to 0..100
                x_value <= (vxx < 0) ? 7'd0 : (vxx > 100) ? 7'd100 : vxx[6:0];
                y_value <= (vyy < 0) ? 7'd0 : (vyy > 100) ? 7'd100 : vyy[6:0];
            end
        end
    end
endmodule
`default_nettype wire
