// tb_alu.sv — o mesmo testbench do `verilog/tb_alu.v`, em SystemVerilog.
//
//     $ verilator --binary --timing -Wno-fatal \
//         --top-module tb_alu -Mdir build/obj_sv -o tb_sv \
//         systemverilog/alu.sv systemverilog/tb_alu.sv
//     ./build/obj_sv/tb_sv +casos=dados/casos.txt
//
// ## O que muda em relação ao testbench Verilog-2001
//
//   * `break` em vez de `disable` para sair do laço;
//   * `logic` em vez de `reg`/`wire`;
//   * `string` como TIPO, em vez de `reg [1023:0]` -- que é a diferença mais
//     prática das três, porque um caminho de arquivo num vetor de bits é um
//     truque, não um tipo.
//
// ## O comentario que impedia a compilacao
//
// A linha de invocacao acima comeca com `$ `. O cifrao nao e enfeite de
// prompt: sem ele, **o arquivo nao compila**.
//
// O Verilator trata todo comentario cuja PRIMEIRA PALAVRA seja `verilator`
// como uma diretiva de lint -- `// verilator lint_off WIDTH` e a forma
// comum. Escrever o comando de invocacao num comentario, que e o padrao de
// todo arquivo deste portfolio, produzia:
//
//     %Error: Unknown verilator comment:
//         '/*verilator --binary --timing -Wno-fatal \*/'
//
// Note o que a mensagem mostra: ela converteu `//` em `/* */` e devolveu o
// texto como se fosse uma diretiva malformada. A causa -- "a palavra
// `verilator` em inicio de comentario e reservada" -- nao aparece em lugar
// nenhum, e a linha apontada e a linha certa pelo motivo errado.
//
// Verilog e VHDL aceitaram os mesmos comentarios sem reclamar. A diferenca
// nao e da linguagem: e desta ferramenta.
//
// ## E por que o Verilator precisa de `--timing`
//
// O Verilator nasceu como ferramenta de SÍNTESE-simulação: ele traduz para
// C++ e, por padrão, só entende blocos sincronizados por relógio. Atrasos
// como `#1` eram simplesmente IGNORADOS -- com um aviso.
//
// Isso importa aqui: o `#1` deste testbench é o que garante que `y` já reagiu
// antes de ser impresso. Ignorá-lo produziria a saída deslocada em uma linha
// descrita no `verilog/tb_alu.v`.
//
// A opção `--timing` (Verilator 5) faz os atrasos valerem. Sem ela o
// resultado estaria errado de um jeito que a comparação pega -- mas é melhor
// não depender da comparação para descobrir que a flag faltou, e por isso
// o `verifica.sh` a passa explicitamente e este comentário existe.

`default_nettype none

module tb_alu;

    logic [31:0] a;
    logic [31:0] b;
    logic [3:0]  sel;
    logic [31:0] y;

    alu dut (.a(a), .b(b), .sel(sel), .y(y));

    int fh;
    int lidos;
    int n;

    // `string` é um TIPO em SystemVerilog. Em Verilog-2001 o caminho do
    // arquivo vai num `reg [1023:0]`, que é um vetor de bits usado como
    // texto -- funciona, e limita o caminho a 128 caracteres sem avisar.
    string caminho;

    logic [31:0] sel_lido;

    initial begin
        if (!$value$plusargs("casos=%s", caminho)) begin
            $display("uso: +casos=<arquivo>");
            $finish;
        end

        fh = $fopen(caminho, "r");
        if (fh == 0) begin
            $display("erro: nao consegui abrir %s", caminho);
            $finish;
        end

        n = 0;
        forever begin
            lidos = $fscanf(fh, "%h %h %h\n", a, b, sel_lido);
            // `break`, que o Verilog-2001 não tem. Lá a saída do laço é
            // `disable`, e a diferença é só de legibilidade -- nenhum dos
            // dois verifica nada a mais.
            if (lidos != 3) break;

            sel = sel_lido[3:0];

            // O mesmo `#1` do testbench Verilog, e pelo mesmo motivo. Ver o
            // cabeçalho: o Verilator só o respeita com `--timing`.
            #1;

            $display("%08h", y);
            n++;
        end

        $fclose(fh);
        if (n == 0)
            $display("erro: nenhum caso lido");
        $finish;
    end

endmodule

`default_nettype wire
