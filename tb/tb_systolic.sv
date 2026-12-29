`timescale 1ns/1ps
module tb_systolic;
    logic         clk = 0;
    logic         rst_n;
    logic         clear_acc;
    logic         w_load_en;
    logic [3:0]   a_valid_in;
    logic [31:0]  w_col_in_packed;
    logic [31:0]  a_row_in_packed;

    logic [127:0] p_base_out_packed;
    logic [15:0]  pe_base_active;

    logic [127:0] p_zs_out_packed;
    logic [15:0]  pe_zs_active;
    logic [15:0]  pe_zs_skipped;

    always #5 clk = ~clk;

    systolic_4x4_baseline u_base (
        .clk              (clk),
        .rst_n            (rst_n),
        .clear_acc        (clear_acc),
        .w_load_en        (w_load_en),
        .a_valid_in       (a_valid_in),
        .w_col_in_packed  (w_col_in_packed),
        .a_row_in_packed  (a_row_in_packed),
        .p_col_out_packed (p_base_out_packed),
        .pe_mac_active    (pe_base_active)
    );

    systolic_4x4_zero_skip u_zs (
        .clk              (clk),
        .rst_n            (rst_n),
        .clear_acc        (clear_acc),
        .w_load_en        (w_load_en),
        .a_valid_in       (a_valid_in),
        .w_col_in_packed  (w_col_in_packed),
        .a_row_in_packed  (a_row_in_packed),
        .p_col_out_packed (p_zs_out_packed),
        .pe_mac_active    (pe_zs_active),
        .pe_mac_skipped   (pe_zs_skipped)
    );

    logic signed [7:0]  A_mem      [0:3][0:3];
    logic signed [7:0]  W_mem      [0:3][0:3];
    logic signed [31:0] C_ref      [0:3][0:3];
    logic signed [31:0] C_base_got [0:3][0:3];
    logic signed [31:0] C_zs_got   [0:3][0:3];

    int total_failures = 0;

    task automatic run_case(input string name);
        int i, j, k, t, idx, out_i;
        int mismatches;
        int ops_base, ops_zs, skip_zs;
        int fd_a, fd_w, fd_c, r;
        logic [31:0] t0, t1, t2, t3;
        real skip_pct;
        string path_a, path_w, path_c;

        path_a = $sformatf("vectors/%s_A.hex", name);
        path_w = $sformatf("vectors/%s_W.hex", name);
        path_c = $sformatf("vectors/%s_C_ref.hex", name);

        fd_a = $fopen(path_a, "r");
        fd_w = $fopen(path_w, "r");
        fd_c = $fopen(path_c, "r");
        if (!fd_a || !fd_w || !fd_c) begin
            $fatal(1, "Failed opening vector files for %s", name);
        end

        for (i = 0; i < 4; i++) begin
            r = $fscanf(fd_a, "%h %h %h %h", t0, t1, t2, t3);
            A_mem[i][0] = t0[7:0]; A_mem[i][1] = t1[7:0];
            A_mem[i][2] = t2[7:0]; A_mem[i][3] = t3[7:0];

            r = $fscanf(fd_w, "%h %h %h %h", t0, t1, t2, t3);
            W_mem[i][0] = t0[7:0]; W_mem[i][1] = t1[7:0];
            W_mem[i][2] = t2[7:0]; W_mem[i][3] = t3[7:0];

            r = $fscanf(fd_c, "%h %h %h %h", t0, t1, t2, t3);
            C_ref[i][0] = t0; C_ref[i][1] = t1;
            C_ref[i][2] = t2; C_ref[i][3] = t3;
        end
        $fclose(fd_a); $fclose(fd_w); $fclose(fd_c);

        // 1. Reset
        rst_n = 0; clear_acc = 1; w_load_en = 0; a_valid_in = 4'b0000;
        w_col_in_packed = 32'd0;
        a_row_in_packed = 32'd0;
        repeat (2) @(posedge clk);
        #1;
        rst_n = 1; clear_acc = 0;

        // 2. Vertical shift-preload weights (row 3 down to row 0)
        w_load_en = 1;
        for (k = 3; k >= 0; k--) begin
            for (j = 0; j < 4; j++)
                w_col_in_packed[j*8 +: 8] = W_mem[k][j];
            @(posedge clk);
            #1;
        end
        w_load_en = 0;
        w_col_in_packed = 32'd0;

        // 3. Clear pipeline registers before streaming
        clear_acc = 1;
        @(posedge clk);
        #1;
        clear_acc = 0;

        ops_base = 0;
        ops_zs   = 0;
        skip_zs  = 0;

        // 4. Stream diagonally skewed activations (t = 0..9) and drain C[i][j]
        for (t = 0; t < 10; t++) begin
            for (k = 0; k < 4; k++) begin
                if ((t >= k) && (t < k + 4)) begin
                    a_row_in_packed[k*8 +: 8] = A_mem[t - k][k];
                    a_valid_in[k] = 1'b1;
                end else begin
                    a_row_in_packed[k*8 +: 8] = 8'd0;
                    a_valid_in[k] = 1'b0;
                end
            end

            #1;
            for (idx = 0; idx < 16; idx++) begin
                ops_base += pe_base_active[idx];
                ops_zs   += pe_zs_active[idx];
                skip_zs  += pe_zs_skipped[idx];
            end

            @(posedge clk);
            #1;

            for (j = 0; j < 4; j++) begin
                out_i = t - j - 3;
                if ((out_i >= 0) && (out_i < 4)) begin
                    C_base_got[out_i][j] = $signed(p_base_out_packed[j*32 +: 32]);
                    C_zs_got[out_i][j]   = $signed(p_zs_out_packed[j*32 +: 32]);
                end
            end
        end

        // 5. Compare both DUTs against Python golden C_ref
        mismatches = 0;
        for (i = 0; i < 4; i++) begin
            for (j = 0; j < 4; j++) begin
                if (C_base_got[i][j] !== C_ref[i][j] || C_zs_got[i][j] !== C_ref[i][j]) begin
                    $display("  MISMATCH [%s] C[%0d][%0d]: ref=%0d base=%0d zs=%0d",
                             name, i, j, C_ref[i][j], C_base_got[i][j], C_zs_got[i][j]);
                    mismatches++;
                end
            end
        end
        total_failures += mismatches;

        skip_pct = (ops_base > 0) ? (100.0 * skip_zs / ops_base) : 0.0;
        $display("%-16s | mismatches=%0d | base_mac=%2d | zs_mac=%2d | zs_skip=%2d | skip_rate=%5.1f%%",
                 name, mismatches, ops_base, ops_zs, skip_zs, skip_pct);
    endtask

    initial begin
        $dumpfile("waves/systolic_sim.vcd");
        $dumpvars(0, tb_systolic);

        $display("====================================================================================");
        run_case("corner_all_zero");
        run_case("corner_min_neg");
        run_case("dense_0pct");
        run_case("sparse_25pct");
        run_case("sparse_50pct");
        run_case("sparse_75pct");
        run_case("sparse_90pct");
        $display("====================================================================================");

        if (total_failures == 0)
            $display("PASS: All 7 test cases matched Python golden reference with 0 mismatches.");
        else
            $display("FAIL: %0d total element mismatches.", total_failures);

        $finish;
    end
endmodule
