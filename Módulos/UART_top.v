`timescale 1ns / 1ps

module UART_top(
    input wire clk_in,
    input wire rst,
    
    // Pinos de controle do Baud Rate Generator
    input wire [1:0] baud_rate_sel,

    // Pinos de controle do transmissor
    input wire data_ready_tx,     // Sinal de controle indicando que os dados estão prontos para serem enviados
    input wire [7:0] data_in,     // Entrada paralela de dados    
    
    // Pinos de controle do receptor
    input wire data_ready_clr,    // Sinal para limpar a saída de data_ready
    
    // Pinos de controle do transmissor e receptor
    input wire stop_bit,          // Seleção da quantidade de stop bit (1'b0 = 1 stop bit, 1'b1 = 2 stop bit)
    input wire [2:0] data_bits,   // Seleção da quantidade de bits a serem transmitidos. Quantidade de bits - 1 (4 = 5 bits ... 7 = 8 bits) 
    input wire parity,            // Seleção do parity bit (1'b0 = 0 parity bit, 1'b1 = 1 parity bit)
    input wire parity_type,       // Seleção do tipo de paridade (1'b0 = 0 odd parity, 1'b1 = 1 even parity)   
    
    // Entrada serial do Rx
    input wire rx,
    
    // Saída serial do Tx
    output wire tx,
    
    // Sinal de saída do transmissor
    output wire tx_busy,          // Sinal de controle indicando a transmissão de dados
    
    // Sinal de saída do receptor
    output wire rx_busy,          // Sinal de controle indicando a recepção de dados
    output wire data_ready_rx,    // Sinal indicando que o dado pode ser lido
    output wire [7:0] data_out,   // Saida paralela de dados
    output wire parity_err,       // Sinal indicando se o dado possui erro de paridade
    output wire frame_err         // Sinal indicando erro de frame
    );
    
    wire tx_en, rx_en;
    
    Baud_Rate_Generator i_Baud_Rate_Generator (
        .clk_in(clk_in),
        .rst(rst),
        .baud_rate_sel(baud_rate_sel),
        .tx_busy(tx_busy),
        .rx_busy(rx_busy),
        .tx_en(tx_en), 
        .rx_en(rx_en)
    );
    
    UART_TX i_UART_TX (
        .clk_in(clk_in),
        .rst(rst),
        .data_ready(data_ready_tx),
        .tx_en(tx_en),
        .data_in(data_in),
        .stop_bit(stop_bit),
        .data_bits(data_bits),
        .parity(parity),
        .parity_type(parity_type),
        .tx_busy(tx_busy),
        .tx(tx)
    );
    
    UART_RX i_UART_RX(
        .clk_in(clk_in),
        .rst(rst),
        .rx_en(rx_en),
        .rx(rx),
        .data_ready_clr(data_ready_clr),
        .stop_bit(stop_bit),
        .data_bits(data_bits),
        .parity(parity),
        .parity_type(parity_type),
        .rx_busy(rx_busy),
        .data_ready(data_ready_rx),
        .data_out(data_out),
        .parity_err(parity_err),
        .frame_err(frame_err)        
    );
    
endmodule
