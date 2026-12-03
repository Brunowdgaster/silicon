// alu.v — a ALU do RV32I em Verilog-2001.
//
//     iverilog -g2001 -o build/alu_icarus verilog/alu.v verilog/tb_alu.v
//     $ verilator --cc --exe --build verilog/alu.v verilog/sim_alu.cpp
//
// ## Verilog-2001 e não SystemVerilog, de propósito
//
// O arquivo em `systemverilog/` faz a MESMA ALU com os recursos que o
// SystemVerilog acrescentou, e a comparação entre os dois é o conteúdo deste
// par: o que mudou em quinze anos de linguagem de descrição de hardware.
//
// Então aqui é Verilog-2001 estrito: `always @(*)`, `reg` para saída de
// bloco procedural, `case` sem `unique`, e nenhum tipo `logic`.
//
// ## O `$ ` antes do comando acima nao e enfeite
//
// O Verilator trata todo comentario cuja PRIMEIRA PALAVRA seja `verilator`
// como diretiva de lint, e recusa o arquivo:
//
//     %Error: Unknown verilator comment: '/*verilator --cc --exe ...*/'
//
// Isto nao e sobre SystemVerilog: este arquivo e Verilog-2001 estrito, e o
// Icarus o compilou com o mesmo comentario sem reclamar. A armadilha e da
// FERRAMENTA, nao da linguagem -- e ela aparece so quando o mesmo arquivo
// passa pelo segundo simulador, que e exatamente o motivo de haver dois.
//
// ## A armadilha central: `signed` não é decoração
//
// Verilog trata todo vetor como NÃO SINALIZADO por padrão. Isso decide duas
// das dez operações:
//
//   * `SLT` precisa comparar como sinalizado — sem `$signed()`, ele vira
//     `SLTU` e **não há aviso de compilação**;
//   * `SRA` precisa deslocar replicando o bit de sinal — e `>>>` só faz isso
//     se o operando for sinalizado. Com operando não sinalizado, `a >>> 4` é
//     deslocamento LÓGICO, apesar do operador parecer aritmético.
//
// A segunda é a mais fina do projeto: o operador existe, compila, e faz a
// coisa errada em silêncio.

`timescale 1ns / 1ps
`default_nettype none

module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  sel,
    output reg  [31:0] y
);

    // Os seletores são `{funct7[5], funct3}` do próprio RV32I, o que permite
    // ligar esta ALU a um decodificador real sem tradução.
    localparam SEL_ADD  = 4'b0000;
    localparam SEL_SUB  = 4'b1000;
    localparam SEL_SLL  = 4'b0001;
    localparam SEL_SLT  = 4'b0010;
    localparam SEL_SLTU = 4'b0011;
    localparam SEL_XOR  = 4'b0100;
    localparam SEL_SRL  = 4'b0101;
    localparam SEL_SRA  = 4'b1101;
    localparam SEL_OR   = 4'b0110;
    localparam SEL_AND  = 4'b0111;

    // O deslocamento usa SÓ os cinco bits baixos de `b`.
    //
    // O RV32I manda `b[4:0]`, então deslocar por 32 é deslocar por ZERO. Uma
    // implementação que use `b` inteiro produz zero, e o erro só aparece
    // quando um programa desloca por um valor grande.
    wire [4:0] desl = b[4:0];

    always @(*) begin
        case (sel)
            // `+` e `-` descartam o transbordo em silêncio, que é o que o
            // RV32I manda: `0x7FFFFFFF + 1` é `0x80000000` e nada acontece.
            // Detecção de transbordo em RISC-V é uma comparação explícita
            // depois, não um sinal da ALU.
            SEL_ADD:  y = a + b;
            SEL_SUB:  y = a - b;

            SEL_SLL:  y = a << desl;

            // `$signed()` nos DOIS operandos. Com ele em um só, o Verilog
            // promove o outro para sinalizado também — o que aqui daria o
            // resultado certo por acidente, e erraria em contextos de
            // largura diferente. Declarar os dois é o que torna a intenção
            // independente da regra de promoção.
            SEL_SLT:  y = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;

            // E aqui NÃO há `$signed`: a comparação é não sinalizada, que é
            // o padrão do Verilog. A diferença entre esta linha e a de cima
            // é a única diferença entre `SLT` e `SLTU`.
            SEL_SLTU: y = (a < b) ? 32'd1 : 32'd0;

            SEL_XOR:  y = a ^ b;

            // `>>` é sempre lógico: entra zero.
            SEL_SRL:  y = a >> desl;

            // `>>>` só é ARITMÉTICO se o operando for sinalizado. Com `a`
            // declarado `wire [31:0]` (não sinalizado), `a >>> desl` seria
            // deslocamento lógico — idêntico a `SRL`, e sem nenhum aviso.
            //
            // O `$signed(a)` é o que faz a diferença, e é por isso que esta
            // linha existe separada com este comentário.
            SEL_SRA:  y = $signed(a) >>> desl;

            SEL_OR:   y = a | b;
            SEL_AND:  y = a & b;

            // O `default` existe porque `case` sem ele num `always @(*)`
            // infere LATCH: se nenhum ramo casar, `y` mantém o valor
            // anterior, e a ALU deixa de ser combinacional.
            //
            // Num simulador isso aparece como "o resultado depende da ordem
            // dos testes" — um sintoma que não menciona latch em lugar
            // nenhum. Zero é o valor escolhido, e o `verifica.sh` testa
            // seletores inválidos para fixá-lo.
            default:  y = 32'd0;
        endcase
    end

endmodule

`default_nettype wire
