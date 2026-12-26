`timescale 1ns/1ps
module button_debounce(input wire clk, reset, raw, output reg press=0);
reg a=1,b=1,stable=1;
reg [20:0] count=0;
always @(posedge clk) begin
 a<=raw; b<=a; press<=0;
 if(reset) begin stable<=1; count<=0; end
 else if(b==stable) count<=0;
 else if(count==21'd999999) begin stable<=b; count<=0; press<=!b; end
 else count<=count+1'b1;
end
endmodule
