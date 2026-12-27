`timescale 1ns / 1ps

module UART_TX_tb(

    );
    
    localparam CLK_PERIOD = 20;   // ns
    localparam BIT_CYCLES = 16;   // Ciclos por bit (tick reduzido para simular rápido)

    reg        clk_in = 1'b0;
    reg        rst = 1'b1;
    reg        data_ready = 1'b0;
    reg  [7:0] data_in = 8'h00;
    reg        stop_bit = 1'b0;
    reg  [2:0] data_bits = 3'd7;
    reg        parity = 1'b0;
    reg        parity_type = 1'b0;
    wire       tx_en, tx_busy, tx;

    UART_TX dut (
        .clk_in(clk_in), .rst(rst), .data_ready(data_ready), .tx_en(tx_en),
        .data_in(data_in), .stop_bit(stop_bit), .data_bits(data_bits),
        .parity(parity), .parity_type(parity_type),
        .tx_busy(tx_busy), .tx(tx)
    );

    always #(CLK_PERIOD/2) clk_in = ~clk_in;

    // Substitui o gerador de baud rate: um pulso a cada BIT_CYCLES
    integer count = 0;
    always @(posedge clk_in)
        count <= (count == BIT_CYCLES - 1) ? 0 : count + 1;
    assign tx_en = (count == 0);

    integer errors = 0;
    integer frames = 0;

    // Envia um quadro e confere a linha em todos os ciclos.
    // disturb = 1: muda as entradas e pulsa data_ready durante a transmissão
    task send_and_check;
        input [7:0] data;
        input [2:0] cfg_bits;
        input       cfg_parity;
        input       cfg_type;      // 0 = ímpar, 1 = par
        input       cfg_stop;
        input       disturb;
        reg [12:0] expected;
        integer n, len, ones, i, k, c, timeout, bad;
        begin
            n = (cfg_bits >= 4) ? cfg_bits + 1 : 8;

            // Monta o quadro esperado: start, dados (LSB primeiro), paridade, stop
            expected    = 13'h1FFF;
            expected[0] = 1'b0;
            ones = 0;
            for (i = 0; i < n; i = i + 1) begin
                expected[i + 1] = data[i];
                ones = ones + data[i];
            end
            len = n + 1;
            if (cfg_parity) begin
                expected[len] = cfg_type ? (ones % 2 == 1) : (ones % 2 == 0);
                len = len + 1;
            end
            len = len + (cfg_stop ? 2 : 1);

            @(negedge clk_in);
            data_in     = data;
            data_bits   = cfg_bits;
            parity      = cfg_parity;
            parity_type = cfg_type;
            stop_bit    = cfg_stop;
            data_ready  = 1'b1;
            @(negedge clk_in);
            data_ready  = 1'b0;

            // Aguarda o início do start bit
            timeout = 0;
            while (tx !== 1'b0 && timeout < 2 * BIT_CYCLES) begin
                @(negedge clk_in);
                timeout = timeout + 1;
            end

            bad = 0;
            for (k = 0; k < len; k = k + 1) begin
                for (c = 0; c < BIT_CYCLES; c = c + 1) begin
                    if (tx !== expected[k] || tx_busy !== 1'b1) bad = bad + 1;

                    if (disturb && k == 2 && c == 3) begin
                        data_in     = ~data;
                        data_bits   = 3'd4;
                        parity      = ~cfg_parity;
                        parity_type = ~cfg_type;
                        stop_bit    = ~cfg_stop;
                        data_ready  = 1'b1;
                    end
                    if (disturb && k == 2 && c == 4) data_ready = 1'b0;

                    @(negedge clk_in);
                end
            end

            // Logo após o último stop bit: linha em repouso e tx_busy em 0
            if (tx !== 1'b1 || tx_busy !== 1'b0) bad = bad + 1;

            frames = frames + 1;
            if (bad != 0) begin
                errors = errors + 1;
                $display("FAIL: data=%h bits=%0d parity=%b type=%b stop=%b (%0d ciclos errados)",
                         data, n, cfg_parity, cfg_type, cfg_stop, bad);
            end
        end
    endtask

    // Confere que a linha permanece em repouso
    task check_idle;
        input integer cycles;
        integer i, bad;
        begin
            bad = 0;
            for (i = 0; i < cycles; i = i + 1) begin
                @(negedge clk_in);
                if (tx !== 1'b1 || tx_busy !== 1'b0) bad = bad + 1;
            end
            if (bad != 0) begin
                errors = errors + 1;
                $display("FAIL: linha fora de repouso (t=%0t)", $time);
            end
        end
    endtask

    function [7:0] pattern;
        input integer i;
        case (i)
            0:       pattern = 8'h00;
            1:       pattern = 8'hFF;
            2:       pattern = 8'h55;
            3:       pattern = 8'hAA;
            4:       pattern = 8'h80;
            default: pattern = 8'h13;
        endcase
    endfunction

    integer b, p, s, d;

    initial begin
        $dumpfile("UART_TX_tb.vcd");
        $dumpvars(0, UART_TX_tb);

        check_idle(4);
        @(negedge clk_in) rst = 1'b0;
        check_idle(3 * BIT_CYCLES);

        $display("--- Todos os formatos ---");
        for (b = 4; b <= 7; b = b + 1)
            for (p = 0; p < 3; p = p + 1)        // 0 = sem, 1 = ímpar, 2 = par
                for (s = 0; s < 2; s = s + 1)
                    for (d = 0; d < 6; d = d + 1)
                        send_and_check(pattern(d), b, p != 0, p == 2, s, 1'b0);

        $display("--- data_bits inválido (0 a 3) vira 8 bits ---");
        for (b = 0; b <= 3; b = b + 1)
            send_and_check(8'hA5, b, 1'b1, 1'b1, 1'b0, 1'b0);

        $display("--- Entradas alteradas durante a transmissão ---");
        send_and_check(8'h3C, 3'd7, 1'b1, 1'b0, 1'b1, 1'b1);
        check_idle(20 * BIT_CYCLES);             // Não pode surgir outro quadro

        $display("--- Reset no meio do quadro ---");
        @(negedge clk_in);
        data_in = 8'h00; data_bits = 3'd7; data_ready = 1'b1;
        @(negedge clk_in) data_ready = 1'b0;
        repeat (4 * BIT_CYCLES) @(negedge clk_in);
        rst = 1'b1;
        @(negedge clk_in);
        check_idle(5);
        rst = 1'b0;
        check_idle(3 * BIT_CYCLES);
        send_and_check(8'h96, 3'd7, 1'b0, 1'b0, 1'b0, 1'b0);

        $display("Quadros verificados: %0d", frames);
        if (errors == 0) $display("=== TODOS OS TESTES PASSARAM ===");
        else             $display("=== %0d ERRO(S) ===", errors);
        $finish;
    end

    // Evita que a simulação trave
    initial begin
        #5_000_000;
        $display("FAIL: tempo limite excedido");
        $finish;
    end
endmodule
