`timescale 1ns / 1ps

module UART_top_tb(

    );
    
    localparam CLK_FREQ   = 50_000_000;
    localparam CLK_PERIOD = 20;   // ns

    reg        clk_in = 1'b0;
    reg        rst = 1'b1;
    reg  [1:0] baud_rate_sel = 2'b11;
    reg        data_ready_tx = 1'b0;
    reg  [7:0] data_in = 8'h00;
    reg        data_ready_clr = 1'b0;
    reg        stop_bit = 1'b0;
    reg  [2:0] data_bits = 3'd7;
    reg        parity = 1'b0;
    reg        parity_type = 1'b0;
    wire       tx_busy, rx_busy, data_ready_rx, parity_err, frame_err;
    wire [7:0] data_out;
    wire       tx;

    // rx vem do próprio tx (loopback) ou de um transmissor externo simulado
    reg  use_ext = 1'b0;
    reg  rx_ext  = 1'b1;
    wire rx = use_ext ? rx_ext : tx;

    UART_top dut (
        .clk_in(clk_in), .rst(rst), .baud_rate_sel(baud_rate_sel),
        .data_ready_tx(data_ready_tx), .data_in(data_in),
        .data_ready_clr(data_ready_clr), .stop_bit(stop_bit),
        .data_bits(data_bits), .parity(parity), .parity_type(parity_type),
        .rx(rx), .tx(tx),
        .tx_busy(tx_busy), .rx_busy(rx_busy), .data_ready_rx(data_ready_rx),
        .data_out(data_out), .parity_err(parity_err), .frame_err(frame_err)
    );

    always #(CLK_PERIOD/2) clk_in = ~clk_in;

    integer errors = 0;
    integer frames = 0;

    function integer baud_of;
        input [1:0] sel;
        case (sel)
            2'b00: baud_of = 9600;
            2'b01: baud_of = 19200;
            2'b10: baud_of = 57600;
            2'b11: baud_of = 115200;
        endcase
    endfunction

    // Duração de um bit do transmissor, em ns
    function integer bit_ns;
        input [1:0] sel;
        bit_ns = (CLK_FREQ / baud_of(sel)) * CLK_PERIOD;
    endfunction

    task fail;
        input [8*48-1:0] msg;
        begin
            errors = errors + 1;
            $display("FAIL: %0s (t=%0t)", msg, $time);
        end
    endtask

    task configure;
        input [1:0] sel;
        input [2:0] cfg_bits;
        input       cfg_parity, cfg_type, cfg_stop;
        begin
            @(negedge clk_in);
            baud_rate_sel = sel;
            data_bits     = cfg_bits;
            parity        = cfg_parity;
            parity_type   = cfg_type;
            stop_bit      = cfg_stop;
            repeat (3) @(negedge clk_in);   // Gerador carrega o novo baud rate
        end
    endtask

    task start_tx;
        input [7:0] data;
        begin
            @(negedge clk_in);
            data_in       = data;
            data_ready_tx = 1'b1;
            @(negedge clk_in);
            data_ready_tx = 1'b0;
        end
    endtask

    // Aguarda a recepção, confere o resultado e limpa data_ready
    task check_rx;
        input [7:0]   data;
        input         perr, ferr;
        input integer timeout_ns;
        integer waited;
        begin
            waited = 0;
            while (data_ready_rx !== 1'b1 && waited < timeout_ns) begin
                @(negedge clk_in);
                waited = waited + CLK_PERIOD;
            end
            if (data_ready_rx !== 1'b1)
                fail("quadro nao recebido");
            else if (data_out !== data || parity_err !== perr || frame_err !== ferr) begin
                errors = errors + 1;
                $display("FAIL: baud=%0d bits=%0d par=%b tipo=%b stop=%b: data=%h (esp. %h) perr=%b ferr=%b",
                         baud_of(baud_rate_sel), data_bits, parity, parity_type, stop_bit,
                         data_out, data, parity_err, frame_err);
            end
            frames = frames + 1;

            wait (tx_busy === 1'b0 && rx_busy === 1'b0);
            @(negedge clk_in) data_ready_clr = 1'b1;
            @(negedge clk_in) data_ready_clr = 1'b0;
            if (data_ready_rx !== 1'b0) fail("data_ready_clr nao limpou");
        end
    endtask

    task loopback;
        input [7:0] data;
        reg [7:0] mask;
        begin
            mask = 8'hFF >> (7 - ((data_bits >= 4) ? data_bits : 3'd7));
            start_tx(data);
            check_rx(data & mask, 1'b0, 1'b0, 15 * bit_ns(baud_rate_sel));
        end
    endtask

    // Mede o start bit (o LSB do dado é 1, então a linha sobe logo depois)
    task check_bit_time;
        time t0;
        integer measured;
        begin
            fork
                start_tx(8'hFF);
                begin
                    @(negedge tx) t0 = $time;
                    @(posedge tx) measured = $time - t0;
                end
            join
            if (measured != bit_ns(baud_rate_sel)) begin
                errors = errors + 1;
                $display("FAIL: %0d baud: bit de %0d ns (esperado %0d)",
                         baud_of(baud_rate_sel), measured, bit_ns(baud_rate_sel));
            end
            check_rx(8'hFF, 1'b0, 1'b0, 15 * bit_ns(baud_rate_sel));
        end
    endtask

    // Transmissor externo: envia um quadro em rx_ext com a configuração atual
    task send_ext;
        input [7:0] data;
        input       bad_parity, bad_stop;
        integer i, n, ones;
        begin
            n = (data_bits >= 4) ? data_bits + 1 : 8;
            rx_ext = 1'b0;
            #(bit_ns(baud_rate_sel));
            ones = 0;
            for (i = 0; i < n; i = i + 1) begin
                rx_ext = data[i];
                ones = ones + data[i];
                #(bit_ns(baud_rate_sel));
            end
            if (parity) begin
                rx_ext = (parity_type ? (ones % 2 == 1) : (ones % 2 == 0)) ^ bad_parity;
                #(bit_ns(baud_rate_sel));
            end
            rx_ext = ~bad_stop;
            #(bit_ns(baud_rate_sel));
            if (stop_bit) begin
                rx_ext = 1'b1;
                #(bit_ns(baud_rate_sel));
            end
            rx_ext = 1'b1;
        end
    endtask

    // Decodifica um quadro de 8N1 na saída tx
    task check_tx_8n1;
        input [7:0] data;
        integer i;
        reg [7:0] value;
        begin
            @(negedge tx);
            #(bit_ns(baud_rate_sel) * 3 / 2);       // Meio do primeiro bit de dado
            for (i = 0; i < 8; i = i + 1) begin
                value[i] = tx;
                #(bit_ns(baud_rate_sel));
            end
            if (value !== data || tx !== 1'b1) fail("quadro incorreto na saida tx");
        end
    endtask

    integer sel, b, p, s;

    initial begin
        $dumpfile("UART_top_tb.vcd");
        $dumpvars(0, UART_top_tb);

        repeat (10) @(negedge clk_in);
        if (tx_busy !== 1'b0 || rx_busy !== 1'b0 || data_ready_rx !== 1'b0 ||
            tx !== 1'b1)
            fail("estado incorreto no reset");
        rst = 1'b0;

        $display("--- Baud rates ---");
        for (sel = 0; sel < 4; sel = sel + 1) begin
            configure(sel, 3'd7, 1'b0, 1'b0, 1'b0);
            check_bit_time;
            configure(sel, 3'd4, 1'b0, 1'b0, 1'b0);   loopback(8'h15);  // 5N1
            configure(sel, 3'd6, 1'b1, 1'b1, 1'b1);   loopback(8'h55);  // 7E2
            configure(sel, 3'd7, 1'b1, 1'b0, 1'b0);   loopback(8'hA3);  // 8O1
        end

        $display("--- Todos os formatos (115200) ---");
        for (b = 4; b <= 7; b = b + 1)
            for (p = 0; p < 3; p = p + 1)          // 0 = sem, 1 = impar, 2 = par
                for (s = 0; s < 2; s = s + 1) begin
                    configure(2'b11, b, p != 0, p == 2, s);
                    loopback(8'h00);
                    loopback(8'hFF);
                    loopback(8'h55);
                    loopback(8'hAA);
                end

        $display("--- Troca de baud rate durante a transmissao ---");
        configure(2'b11, 3'd7, 1'b0, 1'b0, 1'b0);
        start_tx(8'hC6);
        #(3 * bit_ns(2'b11));
        baud_rate_sel = 2'b00;                     // Só pode valer após o quadro
        check_rx(8'hC6, 1'b0, 1'b0, 15 * bit_ns(2'b11));
        repeat (3) @(negedge clk_in);
        check_bit_time;                            // Agora em 9600

        $display("--- data_ready_tx ignorado com tx_busy ---");
        configure(2'b11, 3'd7, 1'b0, 1'b0, 1'b0);
        start_tx(8'h3C);
        #(3 * bit_ns(2'b11));
        start_tx(8'hF0);
        check_rx(8'h3C, 1'b0, 1'b0, 15 * bit_ns(2'b11));
        #(15 * bit_ns(2'b11));
        if (data_ready_rx !== 1'b0 || tx_busy !== 1'b0) fail("quadro extra transmitido");

        use_ext = 1'b1;

        $display("--- Recepcao externa ---");
        for (sel = 0; sel < 4; sel = sel + 1) begin
            configure(sel, 3'd7, 1'b0, 1'b0, 1'b0);
            fork
                send_ext(8'hB4, 1'b0, 1'b0);
                check_rx(8'hB4, 1'b0, 1'b0, 15 * bit_ns(sel));
            join
            if (tx !== 1'b1 || tx_busy !== 1'b0) fail("tx ativo sem pedido de envio");
        end

        $display("--- Full duplex ---");
        configure(2'b11, 3'd7, 1'b0, 1'b0, 1'b0);
        fork
            start_tx(8'h2D);
            check_tx_8n1(8'h2D);
            begin
                #(3 * bit_ns(2'b11));               // Quadros defasados
                send_ext(8'hD2, 1'b0, 1'b0);
            end
            check_rx(8'hD2, 1'b0, 1'b0, 20 * bit_ns(2'b11));
        join

        $display("--- Erro de paridade ---");
        configure(2'b11, 3'd7, 1'b1, 1'b1, 1'b0);
        fork
            send_ext(8'h5A, 1'b1, 1'b0);
            check_rx(8'h5A, 1'b1, 1'b0, 15 * bit_ns(2'b11));
        join

        $display("--- Erro de frame ---");
        configure(2'b11, 3'd7, 1'b0, 1'b0, 1'b0);
        fork
            send_ext(8'h96, 1'b0, 1'b1);
            check_rx(8'h96, 1'b0, 1'b1, 15 * bit_ns(2'b11));
        join
        #(2 * bit_ns(2'b11));

        use_ext = 1'b0;
        loopback(8'hC3);

        $display("--- Reset no meio do quadro ---");
        start_tx(8'h00);
        #(4 * bit_ns(2'b11));
        rst = 1'b1;
        repeat (5) @(negedge clk_in);
        if (tx_busy !== 1'b0 || rx_busy !== 1'b0 || data_ready_rx !== 1'b0 ||
            tx !== 1'b1)
            fail("reset nao interrompeu o quadro");
        rst = 1'b0;
        #(2 * bit_ns(2'b11));
        loopback(8'h69);

        $display("Quadros conferidos: %0d", frames);
        if (errors == 0) $display("=== TODOS OS TESTES PASSARAM ===");
        else             $display("=== %0d ERRO(S) ===", errors);
        $finish;
    end

    // Evita que a simulação trave
    initial begin
        #200_000_000;
        $display("FAIL: tempo limite excedido");
        $finish;
    end
endmodule
