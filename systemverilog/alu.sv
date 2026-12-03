// alu.sv — a MESMA ALU do RV32I, em SystemVerilog.
//
//     $ verilator --binary -o ../../build/tb_sv --top tb_alu \
//         systemverilog/alu.sv systemverilog/tb_alu.sv
//
// ## O que este arquivo mede
//
// Não é "uma terceira implementação". É **a mesma ALU do `verilog/alu.v`**,
// escrita com o que o SystemVerilog acrescentou ao Verilog-2001 — e a
// comparação entre os dois arquivos é o conteúdo deste par.
//
// ### As cinco diferenças, e qual delas importa
//
// | | Verilog-2001 | SystemVerilog |
// |---|---|---|
// | tipo de sinal | `wire` / `reg`, e escolher errado é erro | **`logic`**, que serve aos dois |
// | bloco combinacional | `always @(*)` | **`always_comb`** |
// | enumeração de seletores | `localparam` solto | **`typedef enum`** |
// | saída de bloco | `reg` obrigatório | `logic` |
// | sair de laço | `disable` | `break` |
//
// **A segunda é a única que muda o que o compilador verifica.**
//
// `always @(*)` não promete nada: se um ramo do `case` não atribuir `y`, o
// sintetizador infere um **latch** e o bloco deixa de ser combinacional. O
// aviso, quando vem, vem da ferramenta de síntese — tarde.
//
// `always_comb` é uma **declaração de intenção verificada**: o compilador
// exige que toda saída seja atribuída em todo caminho, e reclama na
// compilação. O `default` que o `verilog/alu.v` tem por disciplina, aqui é
// exigido pela linguagem.
//
// > É o mesmo padrão do par Verilog/VHDL documentado em `vhdl/alu.vhd`: o
// > erro que uma linguagem deixa passar, a outra recusa. A diferença é que
// > aqui as duas são a MESMA linguagem, quinze anos depois.
//
// ### E o que NÃO mudou
//
// `logic` continua **não sinalizado por padrão**. `$signed()` é tão
// necessário aqui quanto no Verilog-2001, e `>>>` continua sendo
// deslocamento lógico se o operando não for sinalizado.
//
// A armadilha mais fina do projeto sobreviveu à revisão da linguagem.

`default_nettype none

module alu (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [3:0]  sel,
    output logic [31:0] y
);

    // `typedef enum` em vez de `localparam` solto.
    //
    // O ganho não é estético: com um enum, atribuir um valor que não pertence
    // a ele é um aviso, e um `case` sobre o enum pode ser verificado quanto a
    // ramos faltando. Com `localparam`, o `case` é sobre um vetor de 4 bits e
    // o compilador não sabe quais valores são válidos.
    typedef enum logic [3:0] {
        SEL_ADD  = 4'b0000,
        SEL_SUB  = 4'b1000,
        SEL_SLL  = 4'b0001,
        SEL_SLT  = 4'b0010,
        SEL_SLTU = 4'b0011,
        SEL_XOR  = 4'b0100,
        SEL_SRL  = 4'b0101,
        SEL_SRA  = 4'b1101,
        SEL_OR   = 4'b0110,
        SEL_AND  = 4'b0111
    } sel_e;

    // O deslocamento usa SÓ os cinco bits baixos de `b`, como o RV32I manda.
    logic [4:0] desl;
    assign desl = b[4:0];

    // `always_comb` e não `always @(*)`. Ver o cabeçalho: esta é a única das
    // cinco diferenças que muda o que o compilador verifica.
    always_comb begin
        // `unique case` diria ao compilador que os ramos são mutuamente
        // exclusivos e que um deles SEMPRE casa -- e aqui isso seria falso,
        // porque seletores inválidos existem e o conjunto de testes os
        // exercita de propósito.
        //
        // Declarar `unique` sobre um case que pode não casar produz um aviso
        // em tempo de SIMULAÇÃO, não de compilação: a ferramenta avisa quando
        // o caso acontece. Seria trocar um erro cedo por um aviso tarde.
        case (sel)
            SEL_ADD:  y = a + b;
            SEL_SUB:  y = a - b;
            SEL_SLL:  y = a << desl;

            // `$signed()` nos dois operandos -- igual ao Verilog-2001, porque
            // `logic` também é não sinalizado por padrão. Nada mudou aqui.
            SEL_SLT:  y = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
            SEL_SLTU: y = (a < b) ? 32'd1 : 32'd0;

            SEL_XOR:  y = a ^ b;
            SEL_SRL:  y = a >> desl;

            // E o `>>>` continua sendo lógico sem `$signed()`. A armadilha
            // mais fina do projeto sobreviveu à revisão da linguagem.
            SEL_SRA:  y = $signed(a) >>> desl;

            SEL_OR:   y = a | b;
            SEL_AND:  y = a & b;
            default:  y = 32'd0;
        endcase
    end

endmodule

`default_nettype wire
