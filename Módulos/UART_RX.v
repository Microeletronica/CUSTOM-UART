`timescale 1ns / 1ps

module UART_RX(
    input wire clk_in,
    input wire rst,
    
    input wire rx_en,             // Sinal de enable produzido pelo baud rate generator
    input wire rx,                // Entrada serial de dados
    input wire data_ready_clr,    // Sinal para limpar a saída de data_ready
    input wire stop_bit,          // Seleção da quantidade de stop bit (1'b0 = 1 stop bit, 1'b1 = 2 stop bit)
    input wire [2:0] data_bits,   // Seleção da quantidade de bits a serem recebidos. Quantidade de bits - 1 (4 = 5 bits ... 7 = 8 bits) 
    input wire parity,            // Seleção do parity bit (1'b0 = 0 parity bit, 1'b1 = 1 parity bit)
    input wire parity_type,       // Seleção do tipo de paridade (1'b0 = 0 odd parity, 1'b1 = 1 even parity)

    output wire rx_busy,          // Sinal de controle indicando a recepção de dados
    output reg data_ready,        // Sinal indicando que o dado pode ser lido
    output reg [7:0] data_out,    // Saida paralela de dados
    output reg parity_err,          // Sinal indicando se o dado possui erro de paridade
    output reg frame_err          // Sinal indicando erro de frame
    );
    
    // Estados da FSM
    localparam START  = 2'b00;
    localparam DATA   = 2'b01;
    localparam PARITY = 2'b10;
    localparam STOP   = 2'b11;
    
    // Inicializa a saída indicando que o dado não pode ser lido
    initial begin
        data_ready = 1'b0;
        data_out   = 8'h00;
        parity_err   = 1'b0;
        frame_err  = 1'b0; 
    end
    
    
    reg [1:0] state = START;          // Estado da FSM
    reg [7:0] temp_register = 8'h00;  // Armazena temporariamente o dado de entrada
    reg [3:0] sample = 4'h0;          // Contador de amostras
    reg [3:0] index = 4'h0;           // Índice do dado a ser lido
    reg [3:0] last_index = 4'h8;      // Índice do último bit a ser recebido
    reg stop_count;                   // Conta a quantidade de stop bits (1'b0 -> 1 stop bit, 1'b1 -> 2 stop bit)
    reg stop_error;                   // Detecta a existencia de nível lógico baixo durante o estado de Stop, indicando erro de frame
    reg parity_en;                    // Armazena a seleção do parity bit
    reg parity_t;                     // Armazena o tipo de paridade
    reg parity_bit;                   // Armazena o bit de paridade
    reg two_stop;                     // Armazena a seleção da quantidade de stop bit
    reg wait_high = 1'b0;             // Após erro de frame, aguarda a linha voltar ao repouso (evita que a linha presa em nível lógico baixo inicie um novo frame)
    
    // Quantidade de bits (5 a 8). data_bits abaixo de 4 resulta em 8
    wire [3:0] n_bits = (data_bits >= 3'h4) ? data_bits + 1'b1 : 4'h8;
    
    // Sincronizador da entrada serial
    reg rx_meta = 1'b1, rx_sync = 1'b1;
    always @(posedge clk_in) begin
        if (rst) {rx_sync, rx_meta} <= 2'b11;
        else     {rx_sync, rx_meta} <= {rx_meta, rx};
    end
    
    // Máquina de Estados (FSM)
    always @(posedge clk_in) begin 
        if (rst) begin
            state      <= START;
            sample     <= 4'h0;
            data_ready <= 1'b0;
            data_out   <= 8'h00;
            parity_err   <= 1'b0;
            frame_err  <= 1'b0;
            wait_high  <= 1'b0; 
        end
        else begin
            if (data_ready_clr) 
                data_ready <= 1'b0;
            
            if (rx_en) begin // O processamento de dados ocorre a cada tick do módulo Rx produzido pelo baud rate generator
                case (state)
                    START: begin
                        if (rx_sync)
                            wait_high <= 1'b0;
                            
                        if((!rx_sync && !wait_high) || sample != 0) 
                            sample <= sample + 1'b1;
                        
                        if (sample == 4'h8 && rx_sync) begin
                            sample <= 4'h0;          // Falso start (ruído)
                        end                        
                        else if (sample == 4'hF) begin                        
                            sample        <= 4'h0;
                            index         <= 4'b0000;                            
                            temp_register <= 8'h00;
                            last_index    <= n_bits;
                            parity_en     <= parity;
                            parity_t      <= parity_type;
                            two_stop      <= stop_bit;
                            stop_count    <= 1'b0;
                            stop_error    <= 1'b0;                            
                            state         <= DATA;    
                        end
                        
                    end
                    
                    DATA: begin
                        sample <= sample + 1'b1;
                        
                        if (sample == 4'h8) begin  // Amostragem na metade do bit transmitido
                            temp_register[index[2:0]] <= rx_sync;       
                            index                     <= index + 1'b1;  
                        end
                        
                        if (sample == 4'hF && index == last_index) begin
                             state <= parity_en? PARITY : STOP;
                        end                         
                    end
                    
                    PARITY: begin
                        sample <= sample + 1;
                        
                        if (sample == 4'h8) begin  
                            parity_bit <= rx_sync;
                        end
                        
                        if (sample == 15) begin
                             state <= STOP;
                        end
                    end
                    
                    STOP: begin
                        sample <= sample + 1;
                        
                        if (sample == 4'h8) begin
                            if (!rx_sync) // Stop bit em nível lógico baixo indica um erro de frame
                                stop_error <= 1'b1;
                                
                            if (stop_count == two_stop) begin
                                state      <= START;
                                sample     <= 4'h0;
                                data_out   <= temp_register;
                                data_ready <= 1'b1;
                                frame_err  <= stop_error | ~rx_sync;
                                wait_high  <= stop_error | ~rx_sync;
                                parity_err <= parity_en & (parity_t ? ^{parity_bit, temp_register} : ~^{parity_bit, temp_register});
                            end
                            else
                                stop_count <= 1'b1;
                        end
                    end
                endcase
            end
        end
    end
    
    // Indica a recepção de dados quando o módulo não está no estado START
    assign rx_busy = (state != START) || (sample != 4'h0);
    
endmodule
