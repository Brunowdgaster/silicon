// alu_defeituosa.v — a ALU com DUAS armadilhas, de proposito.
//
// ## Para que serve um arquivo errado
//
// O README afirma que `$signed()` e necessario, que `>>>` sem ele e
// deslocamento logico, e que o conjunto de 4200 casos detecta isso.
//
// **Afirmar nao e provar.** Um conjunto de testes que nunca viu uma
// implementacao errada nao demonstrou que detecta erro nenhum -- ele
// demonstrou que quatro implementacoes certas concordam, que e outra coisa.
//
// Este arquivo e a prova. Ele e identico a `alu.v` em tudo, EXCETO as duas
// linhas marcadas, e o `verifica.sh` roda-o esperando que ele **FALHE**:
//
//     if o conjunto aprovar esta ALU:
//         a verificacao inteira perdeu o sentido, e o placar verde das
//         outras quatro nao significa nada
//
// E a mesma asercao de divergencia prevista que o `p11-chain` usa: um teste
// que falha se duas implementacoes PARAREM de discordar.
//
// ## As duas armadilhas, e por que sao estas
//
// Nenhuma das duas e erro de digitacao. As duas sao o que alguem escreve
// quando sabe Verilog o suficiente para usar o operador certo, e nao o
// suficiente para saber que o operador sozinho nao basta.
//
//   1. `a >>> desl` sem `$signed(a)` -- o operador PARECE aritmetico, e e
//      logico. Resultado: `SRA` vira `SRL`.
//   2. `a < b` sem `$signed()` em `SLT` -- resultado: `SLT` vira `SLTU`.
//
// As duas compilam sem aviso no Icarus e no Verilator. Medido, nao suposto.

`timescale 1ns / 1ps
`default_nettype none

module alu_defeituosa (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  sel,
    output reg  [31:0] y
);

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

    wire [4:0] desl = b[4:0];

    always @(*) begin
        case (sel)
            SEL_ADD:  y = a + b;
            SEL_SUB:  y = a - b;
            SEL_SLL:  y = a << desl;

            // >>> ARMADILHA 1: falta `$signed()` nos dois operandos.
            // `SLT` vira `SLTU`, e so casos com um operando negativo
            // revelam.
            SEL_SLT:  y = (a < b) ? 32'd1 : 32'd0;

            SEL_SLTU: y = (a < b) ? 32'd1 : 32'd0;
            SEL_XOR:  y = a ^ b;
            SEL_SRL:  y = a >> desl;

            // >>> ARMADILHA 2: `>>>` sem `$signed(a)`.
            // O operador aritmetico sobre operando NAO SINALIZADO e
            // deslocamento logico. `SRA` vira `SRL`.
            SEL_SRA:  y = a >>> desl;

            SEL_OR:   y = a | b;
            SEL_AND:  y = a & b;
            default:  y = 32'd0;
        endcase
    end

endmodule

`default_nettype wire
