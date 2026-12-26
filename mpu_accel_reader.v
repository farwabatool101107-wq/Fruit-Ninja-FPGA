`timescale 1ns / 1ps
`default_nettype none
// ---------------------------------------------------------------
// MPU6050 accelerometer reader (I2C, 100 kHz, 100 MHz system clock)
// Reads ACCEL_XOUT / ACCEL_YOUT continuously. AD0 low -> addr 0x68.
// ---------------------------------------------------------------
module i2c_byte_master (
    input wire clk, reset,
    input wire go,
    input wire [1:0] cmd,          // 0 START, 1 STOP, 2 WRITE, 3 READ
    input wire [7:0] wdata,
    input wire nack_out,           // READ: 1 = send NACK
    output reg done,
    output reg [7:0] rdata,
    output reg ack_bit,            // WRITE: 0 = slave ACK
    input wire sda_in, scl_in,
    output wire sda_low_o, scl_low_o
);
    reg sda_low = 0, scl_low = 0;
    assign sda_low_o = sda_low;
    assign scl_low_o = scl_low;

    reg [7:0] tick_cnt = 0;
    wire tick = (tick_cnt == 8'd249);          // 4 ticks per bit = 100 kHz
    always @(posedge clk)
        tick_cnt <= (reset || tick) ? 8'd0 : tick_cnt + 1'b1;

    reg busy = 0;
    reg [1:0] c = 0, ph = 0;
    reg [3:0] bitn = 0;
    reg [7:0] sh = 0;
    reg nack = 0;

    always @(posedge clk) begin
        done <= 1'b0;
        if (reset) begin
            busy <= 0; sda_low <= 0; scl_low <= 0; ph <= 0; bitn <= 0;
        end else if (!busy) begin
            if (go) begin
                busy <= 1; c <= cmd; sh <= wdata; nack <= nack_out;
                ph <= 0; bitn <= 0;
            end
        end else if (tick) begin
            ph <= ph + 1'b1;
            case (c)
            2'd0: case (ph)                    // START / repeated START
                0: sda_low <= 0;
                1: scl_low <= 0;
                2: sda_low <= 1;
                3: begin scl_low <= 1; busy <= 0; done <= 1; end
            endcase
            2'd1: case (ph)                    // STOP
                0: sda_low <= 1;
                1: scl_low <= 0;
                2: sda_low <= 0;
                3: begin busy <= 0; done <= 1; end
            endcase
            default: case (ph)                 // WRITE (2) / READ (3) byte + ack
                0: begin
                    if (bitn < 8)
                        sda_low <= (c == 2'd2) ? ~sh[7] : 1'b0;
                    else
                        sda_low <= (c == 2'd2) ? 1'b0 : ~nack;
                end
                1: scl_low <= 0;
                2: begin
                    if (bitn < 8) begin
                        if (c == 2'd3) sh <= {sh[6:0], sda_in};
                    end else if (c == 2'd2) ack_bit <= sda_in;
                end
                3: begin
                    scl_low <= 1;
                    if (bitn < 8 && c == 2'd2) sh <= {sh[6:0], 1'b0};
                    if (bitn == 8) begin
                        busy <= 0; done <= 1; rdata <= sh;
                    end else bitn <= bitn + 1'b1;
                end
            endcase
            endcase
        end
    end
endmodule

module mpu_accel_reader #(parameter [6:0] ADDR = 7'h68) (
    input wire clk, reset,
    inout wire sda, scl,
    output reg connected,
    output reg sample_valid,
    output reg signed [15:0] ax, ay, gx, gy,
    output reg [7:0] whoami,
    output reg [3:0] error_code      // 0 ok, 1 = MPU did not ACK (check wiring/AD0/power)
);
    localparam START = 2'd0, STOP = 2'd1, WR = 2'd2, RD = 2'd3;
    reg go = 0, nack_out = 0;
    reg [1:0] cmd = 0;
    reg [7:0] wdata = 0;
    wire done, ack_bit;
    wire [7:0] rdata;

    i2c_byte_master m (.clk(clk), .reset(reset), .go(go), .cmd(cmd),
        .wdata(wdata), .nack_out(nack_out), .done(done), .rdata(rdata),
        .ack_bit(ack_bit), .sda_in(sda_in), .scl_in(scl_in),
        .sda_low_o(m_sda_low), .scl_low_o(m_scl_low));

    // Auto-detect swapped SDA/SCL wires: each failed attempt tries the next
    // combination of {address 0x68/0x69} x {normal/swapped pins}.
    reg swap = 0;
    wire m_sda_low, m_scl_low;
    wire sda_in = swap ? scl : sda;
    wire scl_in = swap ? sda : scl;
    assign sda = (swap ? m_scl_low : m_sda_low) ? 1'b0 : 1'bz;
    assign scl = (swap ? m_sda_low : m_scl_low) ? 1'b0 : 1'bz;

    reg [6:0] addr = ADDR;      // flips 0x68 <-> 0x69 after each failed attempt (AD0 high/low)
    reg [4:0] step = 0;
    reg [3:0] rc = 0;
    reg waiting = 0;
    reg [19:0] delay = 20'hFFFFF;
    reg [7:0] rb [0:3]; // X and Y accelerometer bytes only

    wire write_step = (step==1)||(step==2)||(step==3)||(step==6)||(step==7)||
                      (step==9)||(step==13)||(step==14)||(step==16);

    always @(posedge clk) begin
        go <= 1'b0;
        sample_valid <= 1'b0;
        if (reset) begin
            step <= 0; rc <= 0; waiting <= 0; delay <= 20'hFFFFF;
            connected <= 0; ax <= 0; ay <= 0; gx <= 0; gy <= 0;
            whoami <= 0; error_code <= 0;
        end else if (delay != 0) begin
            delay <= delay - 1'b1;
        end else if (waiting) begin
            if (done) begin
                waiting <= 0;
                if (write_step && ack_bit) begin
                    connected <= 0; error_code <= 4'd1; step <= 19;
                end else begin
                    step <= step + 1'b1;
                    case (step)
                        4:  delay <= 20'd500000;            // let MPU wake up
                        10: whoami <= rdata;
                        17: begin
                            rb[rc] <= rdata;
                            if (rc != 4'd3) begin rc <= rc + 1'b1; step <= 17; end
                        end
                        18: begin
                            ax <= {rb[0], rb[1]};  ay <= {rb[2], rb[3]};
                            gx <= 0; gy <= 0; // Legacy unused ports; no gyro reads
                            sample_valid <= 1'b1; connected <= 1'b1; error_code <= 0;
                            rc <= 0; step <= 12; delay <= 20'd50000;
                        end
                        19: begin step <= 0; delay <= 20'hFFFFF; addr <= (addr == 7'h68) ? 7'h69 : 7'h68;
                            if (addr == 7'h69) swap <= ~swap; end
                    endcase
                end
            end
        end else begin
            go <= 1'b1; waiting <= 1'b1; nack_out <= 1'b0;
            case (step)
                0, 5, 8, 12, 15: cmd <= START;
                1, 6, 13: begin cmd <= WR; wdata <= {addr, 1'b0}; end
                2:  begin cmd <= WR; wdata <= 8'h6B; end    // PWR_MGMT_1
                3:  begin cmd <= WR; wdata <= 8'h00; end    // wake, internal oscillator (no gyro PLL)
                7:  begin cmd <= WR; wdata <= 8'h75; end    // WHO_AM_I
                14: begin cmd <= WR; wdata <= 8'h3B; end    // ACCEL_XOUT_H (4-byte X/Y burst)
                9, 16: begin cmd <= WR; wdata <= {addr, 1'b1}; end
                10: begin cmd <= RD; nack_out <= 1'b1; end
                17: begin cmd <= RD; nack_out <= (rc == 4'd3); end
                default: cmd <= STOP;                        // 4, 11, 18, 19
            endcase
        end
    end
endmodule
`default_nettype wire
