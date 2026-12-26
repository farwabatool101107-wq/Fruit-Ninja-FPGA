`timescale 1ns / 1ps
`default_nettype none
// Imported from uploaded nine-sensor diagnostic.
module grid_ir_debounce #(
    parameter LEARN_BITS = 24,
    parameter AUTO_RELEARN = 0   // 0 = stay lit for as long as the object is there
)(
    input wire clk, reset, raw,
    output reg active = 0
);
    // Polarity-independent: the resting level learned after reset is "idle",
    // and ANY change from it (active-low OR active-high sensor) = detected.
    reg s1 = 0, s2 = 0, stable = 0, idle = 0, learned = 0;
    reg [15:0] cnt = 0;                       // ~0.65 ms debounce
    reg [LEARN_BITS-1:0] learn = 0;
    reg [28:0] held = 0;
    always @(posedge clk) begin
        s1 <= raw; s2 <= s1;
        if (s2 == stable) cnt <= 0;
        else begin cnt <= cnt + 1'b1; if (&cnt) stable <= s2; end

        if (reset) begin                      // press reset with sensors CLEAR to re-learn
            learned <= 0; learn <= 0; held <= 0; active <= 0;
        end else begin
            if (!learned) begin
                learn <= learn + 1'b1;
                if (&learn) begin idle <= stable; learned <= 1; end
            end else if (AUTO_RELEARN && stable != idle) begin
                held <= held + 1'b1;
                if (&held) begin idle <= stable; held <= 0; end
            end else held <= 0;

            active <= learned && (stable != idle);   // the "~" change detect
        end
    end
endmodule

module ir_grid_swipe #(
    parameter LEARN_BITS = 24,
    parameter AUTO_RELEARN = 0,
    parameter WINDOW = 30_000_000,
    parameter HOLD = 20_000_000,
    parameter STATUS_CYCLES = 100_000_000
)(
    input wire clk, reset,
    input wire [8:0] raw,
    output wire [8:0] active,
    output reg slice = 0,
    output reg [2:0] status = 0 // 0 ready, 2 valid, 3 invalid
);
    genvar k;
    generate for(k=0;k<9;k=k+1) begin : IR
        grid_ir_debounce #(.LEARN_BITS(LEARN_BITS), .AUTO_RELEARN(AUTO_RELEARN)) d
            (.clk(clk), .reset(reset), .raw(raw[k]), .active(active[k]));
    end endgenerate

    // Original game uses an unordered mask, not a designated starting cell.
    reg [8:0] prev = 0, seen = 0;
    reg [25:0] timer = 0;
    reg [31:0] status_timer = 0;
    wire [8:0] rise = active & ~prev;
    wire [8:0] seen_n = seen | rise;
    wire [3:0] cnt = {3'b0,seen_n[0]} + {3'b0,seen_n[1]} +
                     {3'b0,seen_n[2]} + {3'b0,seen_n[3]} +
                     {3'b0,seen_n[4]} + {3'b0,seen_n[5]} +
                     {3'b0,seen_n[6]} + {3'b0,seen_n[7]} + {3'b0,seen_n[8]};
    // Only extra gameplay condition: these eight unordered pairs are invalid.
    wire invalid_pair = (seen_n[0] & seen_n[5]) |
                        (seen_n[0] & seen_n[7]) |
                        (seen_n[1] & seen_n[6]) |
                        (seen_n[1] & seen_n[8]) |
                        (seen_n[2] & seen_n[3]) |
                        (seen_n[2] & seen_n[7]) |
                        (seen_n[3] & seen_n[8]) |
                        (seen_n[5] & seen_n[6]);
    always @(posedge clk) begin
        if(reset) begin
            prev <= active; seen <= 0; timer <= 0; slice <= 0;
            status <= 0; status_timer <= 0;
        end else begin
            prev <= active;
            // Diagnostic display only; does not affect the swipe detector.
            if(status_timer == 0) status <= 0;
            else status_timer <= status_timer - 1'b1;
            // Original game timing and trigger order, plus invalid-pair filter.
            if(slice) begin
                if(timer == 0) begin slice <= 0; seen <= 0; end
                else timer <= timer - 1'b1;
            end else begin
                seen <= seen_n;
                if(invalid_pair) begin
                    seen <= 0; timer <= 0;
                    status <= 3; status_timer <= STATUS_CYCLES;
                end else if(cnt >= 2) begin
                    slice <= 1; timer <= HOLD;
                    status <= 2; status_timer <= STATUS_CYCLES;
                end else if(seen == 0) begin
                    if(rise != 0) timer <= WINDOW;
                end else if(timer == 0) seen <= 0;
                else timer <= timer - 1'b1;
            end
        end
    end
endmodule
`default_nettype wire
