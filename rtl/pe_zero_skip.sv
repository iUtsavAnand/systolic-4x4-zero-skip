`timescale 1ns/1ps
module pe_zero_skip (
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
    output logic               mac_active,
    output logic               mac_skipped
);
    logic signed [7:0]  w_reg;
    logic               w_zero_reg;
    logic signed [7:0]  a_last;
    logic               is_zero_op;
    logic               mac_active_int;
    (* keep *) logic signed [7:0]  a_iso;
    (* keep *) logic signed [31:0] p_iso;
    logic signed [15:0] prod;
    logic signed [31:0] prod_ext;
    logic signed [31:0] p_sum;

    assign w_out          = w_reg;
    assign is_zero_op     = (a_in == 8'sd0) || w_zero_reg;
    assign mac_active_int = valid_in && !is_zero_op;
    assign mac_active     = mac_active_int;
    assign mac_skipped    = valid_in &&  is_zero_op;

    // Operand retention on A (freeze multiplier on skipped cycles; keep W stationary)
    assign a_iso    = mac_active_int ? a_in : a_last;
    assign prod     = a_iso * w_reg;
    assign prod_ext = {{16{prod[15]}}, prod};

    // Operand isolation on 32-bit accumulator adder
    assign p_iso    = mac_active_int ? p_in : 32'sd0;
    assign p_sum    = p_iso + prod_ext;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_reg      <= 8'sd0;
            w_zero_reg <= 1'b1;
            a_last     <= 8'sd0;
            a_out      <= 8'sd0;
            valid_out  <= 1'b0;
            p_out      <= 32'sd0;
        end else begin
            if (w_load_en) begin
                w_reg      <= w_in;
                w_zero_reg <= (w_in == 8'sd0);
            end

            if (clear_acc) begin
                a_last    <= 8'sd0;
                a_out     <= 8'sd0;
                valid_out <= 1'b0;
                p_out     <= 32'sd0;
            end else begin
                a_out     <= a_in;
                valid_out <= valid_in;
                if (mac_active_int) begin
                    a_last <= a_in;
                    p_out  <= p_sum;
                end else begin
                    p_out  <= p_in;
                end
            end
        end
    end
endmodule
