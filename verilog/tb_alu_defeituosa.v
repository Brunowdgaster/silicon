// tb_alu_defeituosa.v — o mesmo testbench, sobre a ALU com armadilhas.
//
// Identico a `tb_alu.v` em tudo exceto a linha que instancia o modulo:
// `alu_defeituosa` em vez de `alu`.
//
// O `verifica.sh` roda este testbench esperando que a comparacao **FALHE**.
// Se ela passar, o conjunto de 4200 casos deixou de detectar as duas
// armadilhas que o README afirma detectar, e o placar verde dos outros
// quatro nao significa mais nada.
//
// Ver `verilog/alu_defeituosa.v` para quais sao as armadilhas e por que sao
// estas.

`timescale 1ns / 1ps
`default_nettype none

module tb_alu;

    reg  [31:0] a;
    reg  [31:0] b;
    reg  [3:0]  sel;
    wire [31:0] y;

    alu_defeituosa dut (.a(a), .b(b), .sel(sel), .y(y));

    integer fh;
    integer lidos;
    integer n;
    reg [1023:0] caminho;

    // Os operandos lidos do arquivo são de 32 bits, mas o seletor é de 4 --
    // e `$fscanf` com `%h` numa variável de 4 bits trunca em silêncio se o
    // arquivo trouxer mais. Ler num `reg [31:0]` e atribuir depois torna o
    // truncamento explícito e deliberado.
    reg [31:0] sel_lido;

    initial begin
        if (!$value$plusargs("casos=%s", caminho)) begin
            $display("uso: +casos=<arquivo>");
            $finish;
        end

        fh = $fopen(caminho, "r");
        if (fh == 0) begin
            $display("erro: nao consegui abrir o arquivo de casos");
            $finish;
        end

        n = 0;
        while (1) begin
            lidos = $fscanf(fh, "%h %h %h\n", a, b, sel_lido);
            if (lidos != 3) begin
                // `disable` em vez de `break`: Verilog-2001 não tem `break`,
                // e esta é a forma canônica de sair de um `while` infinito.
                // O SystemVerilog tem `break`, e o arquivo em
                // `systemverilog/` o usa -- é uma das diferenças que o par
                // mostra.
                $fclose(fh);
                if (n == 0)
                    $display("erro: nenhum caso lido");
                $finish;
            end

            sel = sel_lido[3:0];

            // O `#1` é obrigatório, e é a diferença mais importante entre
            // simular hardware e chamar uma função.
            //
            // A ALU é combinacional, mas o `always @(*)` dela só reage DEPOIS
            // que as entradas mudam -- e dentro de um mesmo passo de tempo, a
            // ordem entre a atribuição e a reação não é garantida.
            //
            // Sem o `#1`, `y` ainda carrega o resultado do caso ANTERIOR
            // quando é impresso. O sintoma é uma saída deslocada em uma
            // linha: todos os valores certos, todos no lugar errado -- e o
            // comparador acusaria divergência em 100% dos casos menos o
            // primeiro.
            #1;

            $display("%08h", y);
            n = n + 1;
        end
    end

endmodule

`default_nettype wire
