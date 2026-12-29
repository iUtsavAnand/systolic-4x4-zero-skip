`timescale 1ns/1ps
module pe_baseline (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               clear_acc,
    input  logic               w_load_en,
    input  logic signed [7:0]  w_in,
    output logic signed [7:0]  w_out,
    input  logic signed [7:0]  a_in,
    output logic signed [7:0]  a_out,
    input  logic               valid_in,
    output logic               valid_out,
    input  logic signed [31:0] p_in,
    output logic signed [31:0] p_out,
    output logic               mac_active
);
    logic signed [7:0]  w_reg;
    logic signed [15:0] prod;
    logic signed [31:0] prod_ext;

    assign w_out      = w_reg;
    assign prod       = a_in * w_reg;
    assign prod_ext   = {{16{prod[15]}}, prod};
    assign mac_active = valid_in;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_reg     <= 8'sd0;
            a_out     <= 8'sd0;
            valid_out <= 1'b0;
            p_out     <= 32'sd0;
        end else begin
            if (w_load_en)
                w_reg <= w_in;

            if (clear_acc) begin
                a_out     <= 8'sd0;
                valid_out <= 1'b0;
                p_out     <= 32'sd0;
            end else begin
                a_out     <= a_in;
                valid_out <= valid_in;
                p_out     <= p_in + prod_ext;
            end
        end
    end
endmodule
