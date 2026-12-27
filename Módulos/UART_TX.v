`timescale 1ns / 1ps

module UART_TX(
    input wire clk_in,
    input wire rst,    
    
    input wire data_ready,        // Sinal de controle indicando que os dados estão prontos para serem enviados
    input wire tx_en,             // Sinal de enable produzido pelo baud rate generator
    input wire [7:0] data_in,     // Entrada paralela de dados
    input wire stop_bit,          // Seleção da quantidade de stop bit (1'b0 = 1 stop bit, 1'b1 = 2 stop bit)
    input wire [2:0] data_bits,   // Seleção da quantidade de bits a serem transmitidos. Quantidade de bits - 1 (4 = 5 bits ... 7 = 8 bits) 
    input wire parity,            // Seleção do parity bit (1'b0 = 0 parity bit, 1'b1 = 1 parity bit)
    input wire parity_type,       // Seleção do tipo de paridade (1'b0 = 0 odd parity, 1'b1 = 1 even parity)
    
    output wire tx_busy,          // Sinal de controle indicando a transmissão de dados
    output reg tx                 // Saída serial de dados 
    );
    
    // Estados da FSM
    localparam IDLE   = 3'b000;
    localparam START  = 3'b001;
    localparam DATA   = 3'b010;
    localparam PARITY = 3'b011;
    localparam STOP   = 3'b100;
    
    // Inicializa o sinal de saída no nível alto (IDLE)
    initial tx = 1'b1;
    
    
    reg [2:0] state       = IDLE;    // Estado da FSM
    reg [7:0] data_buffer = 8'h00;   // Buffer para armazenar o dado de entrada    
    reg [2:0] index       = 3'b000;  // Índice do dado a ser enviado
    reg [2:0] last_index  = 3'b111;  // Índice do último bit a ser transmitido
    reg [1:0] stop_count;            // Conta os ticks em STOP para tx_busy só cair após o último stop bit
    reg parity_en;                   // Armazena a seleção do parity bit
    reg parity_bit;                  // Armazena o bit de paridade
    reg two_stop;                    // Armazena a seleção da quantidade de stop bit
        
    
    // n_bits = quantidade de bits - 1. Valores abaixo de 4 são tratados como 7 (8 bits)
    wire [2:0] n_bits = (data_bits >= 3'd4) ? data_bits : 3'd7;
    
    // Máscara usada para determinação do bit de paridade. Evita que bits não transmitidos interfiram no valor do bit de paridade
    wire [7:0] masked_data = data_in & (8'hFF >> (3'b111 - n_bits));
    
    // Máquina de Estados (FSM)
    always @(posedge clk_in) begin
        if (rst) begin
            state <= IDLE;
            tx <= 1'b1;
        end
        else begin
            case (state)
                
                IDLE: begin
                    tx <= 1'b1;
                    if (data_ready) begin
                        data_buffer <= data_in;
                        last_index  <= n_bits;
                        parity_en   <= parity;
                        parity_bit  <= parity_type ? ^masked_data : ~^masked_data;
                        two_stop    <= stop_bit;
                        index       <= 3'b000;
                        stop_count  <= 2'b00;                        
                        state       <= START;
                    end
                end
                
                START: begin
                    if (tx_en) begin
                        tx    <= 1'b0;
                        state <= DATA;
                    end
                end
                
                DATA: begin
                    if (tx_en) begin
                        tx    <= data_buffer[index];
                        index <= index + 1'b1;
                        
                        if(index == last_index) begin
                            state <= (parity_en)? PARITY : STOP;
                        end                        
                    end
                end
                
                PARITY: begin
                    if (tx_en) begin
                        tx    <= parity_bit;
                        state <= STOP;
                    end
                end
                
                STOP: begin
                    if (tx_en) begin
                        tx <= 1'b1;
                        
                        // Retorna ao estado de IDLE após o último stop bit durar um bit inteiro
                        if (stop_count == (two_stop ? 2'd2 : 2'd1)) begin
                            state <= IDLE;
                        end 
                        else begin
                             stop_count <= stop_count + 1'b1;
                        end 
                    end
                end            
            
                default: begin
                    state <= IDLE;
                    tx    <= 1'b1;
                end
            endcase
        end
    end
    
    
    // Indica a transmissão de dados quando o módulo não está em IDLE
    assign tx_busy = (state != IDLE);
    
endmodule
