`timescale 1ns / 1ps

module UART_RX_tb(

    );
    
    localparam CLK_PERIOD  = 20;                              // ns
    localparam TICK_CYCLES = 4;                               // Ciclos por tick (reduzido)
    localparam BIT_NS      = 16 * TICK_CYCLES * CLK_PERIOD;   // Duração de um bit

    reg        clk_in = 1'b0;
    reg        rst = 1'b1;
    reg        rx = 1'b1;
    reg        data_ready_clr = 1'b0;
    reg        stop_bit = 1'b0;
    reg  [2:0] data_bits = 3'd7;
    reg        parity = 1'b0;
    reg        parity_type = 1'b0;
    wire       rx_en, rx_busy, data_ready, parity_err, frame_err;
    wire [7:0] data_out;

    UART_RX dut (
        .clk_in(clk_in), .rst(rst), .rx_en(rx_en), .rx(rx),
        .data_ready_clr(data_ready_clr), .stop_bit(stop_bit),
        .data_bits(data_bits), .parity(parity), .parity_type(parity_type),
        .rx_busy(rx_busy), .data_ready(data_ready), .data_out(data_out),
        .parity_err(parity_err), .frame_err(frame_err)
    );

    always #(CLK_PERIOD/2) clk_in = ~clk_in;

    // Substitui o gerador de baud rate
    integer count = 0;
    always @(posedge clk_in)
        count <= (count == TICK_CYCLES - 1) ? 0 : count + 1;
    assign rx_en = (count == 0);

    integer errors = 0;
    integer received = 0;     // Quadros entregues pelo receptor
    integer checked = 0;      // Quadros já conferidos
    reg     auto_clr = 1'b1;
    reg     ready_prev = 1'b0;
    reg [7:0] got_data [0:511];
    reg       got_perr [0:511];
    reg       got_ferr [0:511];

    // Monitor: registra cada quadro recebido e limpa data_ready
    always @(negedge clk_in) begin
        if (data_ready === 1'b1 && !ready_prev) begin
            got_data[received] = data_out;
            got_perr[received] = parity_err;
            got_ferr[received] = frame_err;
            received = received + 1;
        end
        ready_prev = (data_ready === 1'b1);
        if (auto_clr) data_ready_clr = (data_ready === 1'b1);
    end

    task fail;
        input [8*48-1:0] msg;
        begin
            errors = errors + 1;
            $display("FAIL: %0s (t=%0t)", msg, $time);
        end
    endtask

    task configure;
        input [2:0] cfg_bits;
        input       cfg_parity, cfg_type, cfg_stop;
        begin
            @(negedge clk_in);
            data_bits   = cfg_bits;
            parity      = cfg_parity;
            parity_type = cfg_type;
            stop_bit    = cfg_stop;
        end
    endtask

    // Gera um quadro serial com a configuração atual.
    // bad_parity inverte a paridade; stop_low[i] força o stop bit i para 0
    task send_frame;
        input [7:0] data;
        input       bad_parity;
        input [1:0] stop_low;
        input real  bit_ns;
        integer i, n, ones, stops;
        reg with_parity, even, two;
        begin
            // Copia a configuração no início do quadro
            n = (data_bits >= 4) ? data_bits + 1 : 8;
            with_parity = parity;
            even = parity_type;
            two = stop_bit;

            rx = 1'b0;
            #(bit_ns);
            ones = 0;
            for (i = 0; i < n; i = i + 1) begin
                rx = data[i];
                ones = ones + data[i];
                #(bit_ns);
            end
            if (with_parity) begin
                rx = (even ? (ones % 2 == 1) : (ones % 2 == 0)) ^ bad_parity;
                #(bit_ns);
            end
            stops = two ? 2 : 1;
            for (i = 0; i < stops; i = i + 1) begin
                rx = ~stop_low[i];
                #(bit_ns);
            end
            rx = 1'b1;
        end
    endtask

    // Confere o próximo quadro da fila de recebidos
    task expect_frame;
        input [7:0] data;
        input       perr, ferr;
        begin
            if (received <= checked)
                fail("quadro nao recebido");
            else begin
                if (got_data[checked] !== data || got_perr[checked] !== perr ||
                    got_ferr[checked] !== ferr) begin
                    errors = errors + 1;
                    $display("FAIL: bits=%0d par=%b tipo=%b stop=%b: data=%h (esp. %h) perr=%b (esp. %b) ferr=%b (esp. %b)",
                             data_bits, parity, parity_type, stop_bit, got_data[checked], data,
                             got_perr[checked], perr, got_ferr[checked], ferr);
                end
                checked = checked + 1;
            end
        end
    endtask

    task expect_nothing;
        begin
            if (received != checked) begin
                fail("quadro inesperado");
                checked = received;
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
    reg [7:0] mask, value;

    initial begin
        $dumpfile("UART_RX_tb.vcd");
        $dumpvars(0, UART_RX_tb);

        repeat (5) @(negedge clk_in);
        rst = 1'b0;
        #(3 * BIT_NS);
        expect_nothing;

        $display("--- Todos os formatos ---");
        for (b = 4; b <= 7; b = b + 1)
            for (p = 0; p < 3; p = p + 1)        // 0 = sem, 1 = impar, 2 = par
                for (s = 0; s < 2; s = s + 1)
                    for (d = 0; d < 6; d = d + 1) begin
                        configure(b, p != 0, p == 2, s);
                        mask  = 8'hFF >> (7 - b);
                        value = pattern(d);
                        send_frame(value, 1'b0, 2'b00, BIT_NS);
                        #(BIT_NS);
                        expect_frame(value & mask, 1'b0, 1'b0);
                        if (rx_busy !== 1'b0) fail("rx_busy preso apos o quadro");
                    end

        $display("--- data_bits invalido vira 8 bits ---");
        for (b = 0; b <= 3; b = b + 1) begin
            configure(b, 1'b1, 1'b1, 1'b0);
            send_frame(8'hA5, 1'b0, 2'b00, BIT_NS);
            #(BIT_NS);
            expect_frame(8'hA5, 1'b0, 1'b0);
        end

        $display("--- Quadros consecutivos ---");
        configure(3'd7, 1'b0, 1'b0, 1'b0);
        for (d = 0; d < 6; d = d + 1)
            send_frame(pattern(d), 1'b0, 2'b00, BIT_NS);
        #(BIT_NS);
        for (d = 0; d < 6; d = d + 1)
            expect_frame(pattern(d), 1'b0, 1'b0);

        $display("--- Erro de paridade ---");
        for (p = 0; p < 2; p = p + 1) begin
            configure(3'd7, 1'b1, p, 1'b0);
            send_frame(8'h3C, 1'b1, 2'b00, BIT_NS);
            #(BIT_NS);
            expect_frame(8'h3C, 1'b1, 1'b0);
            send_frame(8'h3C, 1'b0, 2'b00, BIT_NS);
            #(BIT_NS);
            expect_frame(8'h3C, 1'b0, 1'b0);
        end

        $display("--- Erro de frame ---");
        configure(3'd7, 1'b0, 1'b0, 1'b0);
        send_frame(8'h5A, 1'b0, 2'b01, BIT_NS);
        #(2 * BIT_NS);
        expect_frame(8'h5A, 1'b0, 1'b1);
        configure(3'd7, 1'b0, 1'b0, 1'b1);
        send_frame(8'h5A, 1'b0, 2'b01, BIT_NS);     // Primeiro stop em 0
        #(2 * BIT_NS);
        expect_frame(8'h5A, 1'b0, 1'b1);
        send_frame(8'h5A, 1'b0, 2'b10, BIT_NS);     // Segundo stop em 0
        #(2 * BIT_NS);
        expect_frame(8'h5A, 1'b0, 1'b1);
        send_frame(8'hC3, 1'b0, 2'b00, BIT_NS);     // Recuperacao
        #(BIT_NS);
        expect_frame(8'hC3, 1'b0, 1'b0);

        $display("--- Ruido curto (falso start) ---");
        rx = 1'b0;
        #(BIT_NS / 4);
        rx = 1'b1;
        #(3 * BIT_NS);
        expect_nothing;
        if (rx_busy !== 1'b0) fail("rx_busy preso apos ruido");

        $display("--- Linha presa em nivel baixo ---");
        configure(3'd7, 1'b0, 1'b0, 1'b0);
        rx = 1'b0;
        #(40 * BIT_NS);
        expect_frame(8'h00, 1'b0, 1'b1);
        expect_nothing;
        if (rx_busy !== 1'b0) fail("rx_busy preso com a linha em 0");
        rx = 1'b1;
        #(2 * BIT_NS);
        send_frame(8'h69, 1'b0, 2'b00, BIT_NS);
        #(BIT_NS);
        expect_frame(8'h69, 1'b0, 1'b0);

        $display("--- Configuracao alterada durante o quadro ---");
        configure(3'd7, 1'b1, 1'b1, 1'b0);
        fork
            send_frame(8'hB7, 1'b0, 2'b00, BIT_NS);
            begin
                #(3 * BIT_NS);
                data_bits = 3'd4; parity = 1'b0; parity_type = 1'b0; stop_bit = 1'b1;
            end
        join
        #(BIT_NS);
        expect_frame(8'hB7, 1'b0, 1'b0);

        $display("--- Diferenca de baud rate de 2%% ---");
        configure(3'd7, 1'b1, 1'b1, 1'b1);
        for (d = 0; d < 6; d = d + 1) begin
            send_frame(pattern(d), 1'b0, 2'b00, BIT_NS * 1.02);
            #(BIT_NS);
            expect_frame(pattern(d), 1'b0, 1'b0);
            send_frame(pattern(d), 1'b0, 2'b00, BIT_NS * 0.98);
            #(BIT_NS);
            expect_frame(pattern(d), 1'b0, 1'b0);
        end

        $display("--- data_ready se mantem ate data_ready_clr ---");
        @(negedge clk_in);
        auto_clr = 1'b0;
        send_frame(8'h42, 1'b0, 2'b00, BIT_NS);
        #(3 * BIT_NS);
        expect_frame(8'h42, 1'b0, 1'b0);
        if (data_ready !== 1'b1) fail("data_ready caiu sem data_ready_clr");
        @(negedge clk_in) data_ready_clr = 1'b1;
        @(negedge clk_in) data_ready_clr = 1'b0;
        if (data_ready !== 1'b0) fail("data_ready_clr nao limpou");
        auto_clr = 1'b1;

        $display("--- Reset no meio do quadro ---");
        configure(3'd7, 1'b0, 1'b0, 1'b0);
        rx = 1'b0;
        #(4 * BIT_NS);
        if (rx_busy !== 1'b1) fail("rx_busy em 0 durante a recepcao");
        rx = 1'b1;
        rst = 1'b1;
        repeat (5) @(negedge clk_in);
        if (rx_busy !== 1'b0 || data_ready !== 1'b0 || data_out !== 8'h00)
            fail("reset nao limpou o receptor");
        rst = 1'b0;
        #(12 * BIT_NS);
        expect_nothing;
        send_frame(8'h96, 1'b0, 2'b00, BIT_NS);
        #(BIT_NS);
        expect_frame(8'h96, 1'b0, 1'b0);

        expect_nothing;
        $display("Quadros conferidos: %0d", checked);
        if (errors == 0) $display("=== TODOS OS TESTES PASSARAM ===");
        else             $display("=== %0d ERRO(S) ===", errors);
        $finish;
    end

    // Evita que a simulação trave
    initial begin
        #10_000_000;
        $display("FAIL: tempo limite excedido");
        $finish;
    end
endmodule
