`timescale 1ns / 1ps

module Baud_Rate_Generator_tb(

    );
    
    localparam CLK_FREQ   = 50_000_000;
    localparam CLK_PERIOD = 20;          // ns (50 MHz)

    reg        clk_in        = 1'b0;
    reg        rst           = 1'b1;
    reg  [1:0] baud_rate_sel = 2'b00;
    reg        tx_busy       = 1'b0;
    reg        rx_busy       = 1'b0;
    wire       tx_en, rx_en;

    Baud_Rate_Generator #(.clk_freq(CLK_FREQ)) dut (
        .clk_in(clk_in), .rst(rst), .baud_rate_sel(baud_rate_sel),
        .tx_busy(tx_busy), .rx_busy(rx_busy),
        .tx_en(tx_en), .rx_en(rx_en)
    );

    always #(CLK_PERIOD/2) clk_in = ~clk_in;

    integer errors = 0;
    integer cycle = 0;
    integer tx_last = 0, rx_last = 0;
    integer tx_period = 0, rx_period = 0;
    integer tx_pulses = 0, rx_pulses = 0;
    reg tx_prev = 1'b0, rx_prev = 1'b0;

    // Monitor: mede o período e confere se cada pulso dura um só ciclo
    always @(negedge clk_in) begin
        cycle = cycle + 1;

        if (rx_en === 1'b1) begin
            if (rx_prev === 1'b1) begin
                errors = errors + 1;
                $display("FAIL: rx_en ativo por mais de um ciclo (t=%0t)", $time);
            end
            rx_period = cycle - rx_last;
            rx_last   = cycle;
            rx_pulses = rx_pulses + 1;
        end

        if (tx_en === 1'b1) begin
            if (tx_prev === 1'b1) begin
                errors = errors + 1;
                $display("FAIL: tx_en ativo por mais de um ciclo (t=%0t)", $time);
            end
            tx_period = cycle - tx_last;
            tx_last   = cycle;
            tx_pulses = tx_pulses + 1;
        end

        tx_prev = tx_en;
        rx_prev = rx_en;
    end

    // Verifica os períodos de tx_en e rx_en para o baud rate esperado
    task check_baud;
        input integer baud;
        integer tx_start, rx_start, exp_tx, exp_rx;
        real tx_error, rx_error;
        begin
            exp_tx = CLK_FREQ / baud;
            exp_rx = CLK_FREQ / (baud * 16);

            // Descarta o período de transição
            repeat (2) @(negedge clk_in);
            tx_start = tx_pulses;
            rx_start = rx_pulses;
            wait (tx_pulses >= tx_start + 3);
            wait (rx_pulses >= rx_start + 3);

            tx_error = 100.0 * ((1.0 * CLK_FREQ / tx_period) - baud) / baud;
            rx_error = 100.0 * ((1.0 * CLK_FREQ / (16 * rx_period)) - baud) / baud;

            if (tx_period !== exp_tx || rx_period !== exp_rx) begin
                errors = errors + 1;
                $display("FAIL: %0d baud: tx=%0d (esperado %0d), rx=%0d (esperado %0d)",
                         baud, tx_period, exp_tx, rx_period, exp_rx);
            end
            else if (tx_error > 2.0 || tx_error < -2.0 ||
                     rx_error > 2.0 || rx_error < -2.0) begin
                errors = errors + 1;
                $display("FAIL: %0d baud: erro acima de 2%% (tx=%.2f%%, rx=%.2f%%)",
                         baud, tx_error, rx_error);
            end
            else
                $display("PASS: %0d baud: tx=%0d, rx=%0d ciclos (erro tx=%.2f%%, rx=%.2f%%)",
                         baud, tx_period, rx_period, tx_error, rx_error);
        end
    endtask

    // Os enables devem ficar em 0 durante o reset
    task check_reset;
        integer i, bad;
        begin
            bad = 0;
            for (i = 0; i < 20; i = i + 1) begin
                @(negedge clk_in);
                if (tx_en !== 1'b0 || rx_en !== 1'b0) bad = bad + 1;
            end
            if (bad != 0) begin
                errors = errors + 1;
                $display("FAIL: enables ativos durante o reset");
            end
            else
                $display("PASS: enables inativos durante o reset");
        end
    endtask

    initial begin
        $dumpfile("Baud_Rate_Generator_tb.vcd");
        $dumpvars(0, Baud_Rate_Generator_tb);

        $display("--- Reset ---");
        check_reset;
        @(negedge clk_in) rst = 1'b0;

        $display("--- Todos os baud rates ---");
        baud_rate_sel = 2'b00; check_baud(9600);
        baud_rate_sel = 2'b01; check_baud(19200);
        baud_rate_sel = 2'b10; check_baud(57600);
        baud_rate_sel = 2'b11; check_baud(115200);
        baud_rate_sel = 2'b00; check_baud(9600);

        $display("--- Troca bloqueada por tx_busy ---");
        @(negedge clk_in) tx_busy = 1'b1;
        baud_rate_sel = 2'b11; check_baud(9600);
        @(negedge clk_in) tx_busy = 1'b0;
        check_baud(115200);

        $display("--- Troca bloqueada por rx_busy ---");
        @(negedge clk_in) rx_busy = 1'b1;
        baud_rate_sel = 2'b01; check_baud(115200);
        @(negedge clk_in) rx_busy = 1'b0;
        check_baud(19200);

        $display("--- Reset volta para 9600 ---");
        @(negedge clk_in);
        rst     = 1'b1;
        tx_busy = 1'b1;              // Impede carregar baud_rate_sel apos o reset
        baud_rate_sel = 2'b11;
        check_reset;
        @(negedge clk_in) rst = 1'b0;
        check_baud(9600);

        if (errors == 0) $display("=== TODOS OS TESTES PASSARAM ===");
        else             $display("=== %0d ERRO(S) ===", errors);
        $finish;
    end

    // Evita que a simulação trave se algum enable nunca ocorrer
    initial begin
        #20_000_000;
        $display("FAIL: tempo limite excedido");
        $finish;
    end
    
endmodule
