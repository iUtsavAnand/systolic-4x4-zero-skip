`timescale 1ns/1ps
module systolic_4x4_zero_skip (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         clear_acc,
    input  logic         w_load_en,
    input  logic [3:0]   a_valid_in,
    input  logic [31:0]  w_col_in_packed,
    input  logic [31:0]  a_row_in_packed,
    output logic [127:0] p_col_out_packed,
    output logic [15:0]  pe_mac_active,
    output logic [15:0]  pe_mac_skipped
);
    logic [159:0] a_wire; // 4 rows x 5 cols x 8 bits
    logic [19:0]  v_wire; // 4 rows x 5 cols x 1 bit
    logic [159:0] w_wire; // 5 rows x 4 cols x 8 bits
    logic [639:0] p_wire; // 5 rows x 4 cols x 32 bits

    genvar r, c;
    generate
        for (r = 0; r < 4; r = r + 1) begin : ROW_IN
            assign a_wire[(r*5 + 0)*8 +: 8] = a_row_in_packed[r*8 +: 8];
            assign v_wire[r*5 + 0]          = a_valid_in[r];
        end

        for (c = 0; c < 4; c = c + 1) begin : COL_IO
            assign w_wire[(0*4 + c)*8  +: 8]  = w_col_in_packed[c*8 +: 8];
            assign p_wire[(0*4 + c)*32 +: 32] = 32'sd0;
            assign p_col_out_packed[c*32 +: 32] = p_wire[(4*4 + c)*32 +: 32];
        end

        for (r = 0; r < 4; r = r + 1) begin : GEN_R
            for (c = 0; c < 4; c = c + 1) begin : GEN_C
                pe_zero_skip u_pe (
                    .clk         (clk),
                    .rst_n       (rst_n),
                    .clear_acc   (clear_acc),
                    .w_load_en   (w_load_en),
                    .w_in        (w_wire[(r*4 + c)*8 +: 8]),
                    .w_out       (w_wire[((r+1)*4 + c)*8 +: 8]),
                    .a_in        (a_wire[(r*5 + c)*8 +: 8]),
                    .a_out       (a_wire[(r*5 + (c+1))*8 +: 8]),
                    .valid_in    (v_wire[r*5 + c]),
                    .valid_out   (v_wire[r*5 + (c+1)]),
                    .p_in        (p_wire[(r*4 + c)*32 +: 32]),
                    .p_out       (p_wire[((r+1)*4 + c)*32 +: 32]),
                    .mac_active  (pe_mac_active[r*4 + c]),
                    .mac_skipped (pe_mac_skipped[r*4 + c])
                );
            end
        end
    endgenerate
endmodule
