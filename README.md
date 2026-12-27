# CUSTOM-UART

UART configurável em Verilog.

Inclui transmissor, receptor e gerador de baud rate, com formato de quadro configurável em tempo de execução.

## Características

- Baud rate selecionável: 9600, 19200, 57600 ou 115200
- 5 a 8 bits de dados
- Paridade desativada, ímpar ou par
- 1 ou 2 stop bits
- Receptor com oversampling de 16x e sincronizador de dois flip-flops
- Rejeição de falso start bit
- Detecção de erro de paridade e de frame
- Operação full duplex

## Estrutura do repositório

```
CUSTOM-UART/
├── README.md
├── Módulos/
│   ├── Baud_Rate_Generator.v
│   ├── UART_TX.v
│   ├── UART_RX.v
│   └── UART_top.v
└── Testbench/
    ├── Baud_Rate_Generator_tb.v
    ├── UART_TX_tb.v
    ├── UART_RX_tb.v
    └── UART_top_tb.v
```

## Módulos

| Módulo | Função |
|---|---|
| `Baud_Rate_Generator` | Gera os pulsos `tx_en` (1x o baud rate) e `rx_en` (16x o baud rate) |
| `UART_TX` | Converte o dado paralelo em um quadro serial |
| `UART_RX` | Recebe o quadro serial, entrega o dado e sinaliza erros |
| `UART_top` | Integra os três módulos |

## Portas do `UART_top`

| Porta | Direção | Largura | Descrição |
|---|---|---|---|
| `clk_in` | entrada | 1 | Clock do sistema (50 MHz) |
| `rst` | entrada | 1 | Reset síncrono, ativo em nível alto |
| `baud_rate_sel` | entrada | 2 | Seleção do baud rate |
| `data_ready_tx` | entrada | 1 | Pulso de um ciclo que solicita o envio |
| `data_in` | entrada | 8 | Dado a transmitir |
| `data_ready_clr` | entrada | 1 | Limpa `data_ready_rx` |
| `stop_bit` | entrada | 1 | `0` = 1 stop bit, `1` = 2 stop bits |
| `data_bits` | entrada | 3 | Quantidade de bits de dados menos 1 |
| `parity` | entrada | 1 | `0` = sem paridade, `1` = com paridade |
| `parity_type` | entrada | 1 | `0` = ímpar, `1` = par |
| `rx` | entrada | 1 | Linha serial de recepção |
| `tx` | saída | 1 | Linha serial de transmissão |
| `tx_busy` | saída | 1 | Transmissão em andamento |
| `rx_busy` | saída | 1 | Recepção em andamento |
| `data_ready_rx` | saída | 1 | Há um dado recebido; permanece ativo até ser limpo |
| `data_out` | saída | 8 | Dado recebido (bits não usados em 0) |
| `parity_err` | saída | 1 | Erro de paridade no último quadro |
| `frame_err` | saída | 1 | Stop bit inválido no último quadro |

## Configuração

| `baud_rate_sel` | Baud rate |
|---|---|
| `00` | 9600 |
| `01` | 19200 |
| `10` | 57600 |
| `11` | 115200 |

| `data_bits` | Bits de dados |
|---|---|
| `100` | 5 |
| `101` | 6 |
| `110` | 7 |
| `111` | 8 |
| `000` a `011` | 8 (valor padrão) |

A ordem de transmissão é: start bit, dados (LSB primeiro), paridade (opcional) e stop bits.

### Frequência de clock

O projeto foi testado com 50 MHz, com erro máximo de baud rate de cerca de 0,47%. O parâmetro `clk_freq` pertence ao `Baud_Rate_Generator` e não é repassado pelo `UART_top`. Para usar outro clock, altere o valor padrão no gerador ou repasse o parâmetro pelo top. Verifique o erro resultante, pois os divisores são truncados.

## Como usar

**Transmissão**

1. Aguarde `tx_busy = 0`.
2. Coloque o dado em `data_in` e a configuração nas entradas.
3. Gere um pulso de um ciclo em `data_ready_tx`.

**Recepção**

1. Aguarde `data_ready_rx = 1`.
2. Leia `data_out`, `parity_err` e `frame_err`.
3. Gere um pulso em `data_ready_clr`.

## Simulação

### Icarus Verilog

Execute na raiz do repositório:

```bash
# Gerador de baud rate
iverilog -o sim_baud módulos/Baud_Rate_Generator.v testbench/Baud_Rate_Generator_tb.v
vvp sim_baud

# Transmissor
iverilog -o sim_tx módulos/UART_TX.v testbench/UART_TX_tb.v
vvp sim_tx

# Receptor
iverilog -o sim_rx módulos/UART_RX.v testbench/UART_RX_tb.v
vvp sim_rx

# Sistema completo
iverilog -o sim_top módulos/*.v testbench/UART_top_tb.v
vvp sim_top
```

Cada simulação gera um arquivo `.vcd`, que pode ser aberto no GTKWave.

### Vivado

Adicione `módulos/` em *Design Sources* e `testbench/` em *Simulation Sources*. Defina o testbench desejado como top de simulação e execute `run all`.

## Cobertura dos testes

| Testbench | O que verifica |
|---|---|
| `Baud_Rate_Generator_tb` | Períodos, largura dos pulsos, bloqueio da troca de taxa e reset |
| `UART_TX_tb` | Todos os formatos, temporização bit a bit, entradas alteradas durante o envio e reset |
| `UART_RX_tb` | Todos os formatos, erros, ruído, linha presa em 0, diferença de ±2% no baud rate e reset |
| `UART_top_tb` | Loopback, recepção externa, full duplex, troca de baud rate, erros e reset |

Os testbenches imprimem `FAIL` para cada falha e um resumo ao final.

## Limitações

- Não há FIFO nem sinal de overrun: um novo quadro sobrescreve o dado anterior.
- A configuração do formato é compartilhada entre TX e RX.
- Um pedido de envio feito com `tx_busy = 1` é ignorado.
- A troca de baud rate só ocorre com `tx_busy` e `rx_busy` em 0.
- Após um erro de frame, o receptor espera a linha voltar a 1. Com transmissão contínua, podem ocorrer outros erros até a ressincronização.
