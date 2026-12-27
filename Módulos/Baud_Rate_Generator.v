`timescale 1ns / 1ps

module Baud_Rate_Generator #(
    parameter clk_freq = 50_000_000 // Clock padrão de 50 MHz, mas pode ser ajustado na instanciação do modulo
)
(
    input wire clk_in,
    input wire rst,    
    
    input wire [1:0] baud_rate_sel, // Seleção do valor do baud rate    
    input wire tx_busy, rx_busy,    // Sinal de controle vindo dos módulos Rx e Tx
        
    output wire tx_en, rx_en        // Sinal de enable para os módulos Rx e Tx
);

    // Parametros para determinar o bit time do transmissor para cada um dos possíveis baud rate
    localparam tx_9600 = clk_freq / 9600;
    localparam tx_19200 = clk_freq / 19200;
    localparam tx_57600 = clk_freq / 57600;
    localparam tx_115200 = clk_freq / 115200;
    
    // Parametros para determinar o bit time do receptor para cada um dos possíveis baud rate. O bit time do repector possui um oversample de 16x
    localparam rx_9600 = clk_freq / (9600 * 16);
    localparam rx_19200 = clk_freq / (19200 * 16);
    localparam rx_57600 = clk_freq / (57600 * 16);
    localparam rx_115200 = clk_freq / (115200 * 16);
    
    reg [31 : 0] tx_max_count;
    reg [31 : 0] rx_max_count;
    
    // Seleção do baud rate
    always @(posedge clk_in) begin
        if (rst) begin
             tx_max_count <= tx_9600;
             rx_max_count <= rx_9600;
        end
        else if (!tx_busy && !rx_busy) begin
            case (baud_rate_sel)
                2'b00: begin 
                    tx_max_count <= tx_9600;
                    rx_max_count <= rx_9600;
                    end
                2'b01: begin 
                    tx_max_count <= tx_19200;
                    rx_max_count <= rx_19200;
                    end
                2'b10: begin 
                    tx_max_count <= tx_57600;
                    rx_max_count <= rx_57600;
                    end
                2'b11: begin 
                    tx_max_count <= tx_115200;
                    rx_max_count <= rx_115200;
                    end
                default: begin 
                    tx_max_count <= tx_9600;
                    rx_max_count <= rx_9600;
                    end
            endcase
        end
    end

    // Geração do baud rate para os módulos Rx e Tx
    reg [31 : 0] tx_count;  
    reg [31 : 0] rx_count; 
    
    always @(posedge clk_in) begin    
        if (rst) begin
            tx_count <= 0;
            rx_count <= 0;
        end
        else begin
            tx_count <= (tx_count >= tx_max_count - 1)? 0 : tx_count + 1'b1;        
            rx_count <= (rx_count >= rx_max_count - 1)? 0 : rx_count + 1'b1;
        end              
    end

    // Geração do sinal de enable
    assign tx_en = !rst && (tx_count == 0);
    assign rx_en = !rst && (rx_count == 0); 
endmodule
