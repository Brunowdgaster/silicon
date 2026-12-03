-- alu.vhd — a MESMA ALU do RV32I, em VHDL-2008.
--
--     ghdl -a --std=08 vhdl/alu.vhd vhdl/tb_alu.vhd
--     ghdl -e --std=08 tb_alu
--     ./tb_alu --casos=dados/casos.txt
--
-- ## A diferença central em relação ao Verilog: o tipo carrega o sinal
--
-- Em Verilog, todo vetor é não sinalizado por padrão, e `$signed()` é uma
-- conversão aplicada na expressão. Esquecer a conversão compila e faz a coisa
-- errada **em silêncio** — é a armadilha do `>>>` documentada em
-- `verilog/alu.v`.
--
-- Em VHDL, `signed` e `unsigned` são **tipos diferentes**, do pacote
-- `numeric_std`. Misturá-los é erro de compilação, não comportamento
-- inesperado:
--
--     signal s : signed(31 downto 0);
--     signal u : unsigned(31 downto 0);
--     s < u    -- ERRO: "no function declarations for operator <"
--
-- E `shift_right` é uma função **sobrecarregada**: sobre `unsigned` ela
-- preenche com zero, sobre `signed` ela replica o sinal. Não há um operador
-- `>>>` que mude de comportamento conforme o tipo do operando — há duas
-- chamadas com a mesma grafia e tipos distintos, e o compilador escolhe.
--
-- > O resultado prático: o erro que o Verilog deixa passar, o VHDL recusa.
-- > O preço é a verbosidade das conversões, visível em toda linha abaixo.
--
-- ## E `std_logic_vector` em vez de `unsigned` nas portas
--
-- De propósito, e é a convenção que todo projeto de hardware real usa: a
-- interface é um vetor de bits sem interpretação, e a interpretação acontece
-- dentro. Isso permite ligar esta ALU a qualquer coisa sem conversão na
-- fronteira.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity alu is
    port (
        a   : in  std_logic_vector(31 downto 0);
        b   : in  std_logic_vector(31 downto 0);
        sel : in  std_logic_vector(3 downto 0);
        y   : out std_logic_vector(31 downto 0)
    );
end entity alu;

architecture rtl of alu is

    -- Os seletores são `{funct7[5], funct3}` do próprio RV32I.
    constant SEL_ADD  : std_logic_vector(3 downto 0) := "0000";
    constant SEL_SUB  : std_logic_vector(3 downto 0) := "1000";
    constant SEL_SLL  : std_logic_vector(3 downto 0) := "0001";
    constant SEL_SLT  : std_logic_vector(3 downto 0) := "0010";
    constant SEL_SLTU : std_logic_vector(3 downto 0) := "0011";
    constant SEL_XOR  : std_logic_vector(3 downto 0) := "0100";
    constant SEL_SRL  : std_logic_vector(3 downto 0) := "0101";
    constant SEL_SRA  : std_logic_vector(3 downto 0) := "1101";
    constant SEL_OR   : std_logic_vector(3 downto 0) := "0110";
    constant SEL_AND  : std_logic_vector(3 downto 0) := "0111";

    -- As duas leituras do MESMO vetor de entrada, com interpretações
    -- diferentes. É isto que o Verilog faz com `$signed()` na expressão, e
    -- que aqui é declarado uma vez.
    signal a_u : unsigned(31 downto 0);
    signal b_u : unsigned(31 downto 0);
    signal a_s : signed(31 downto 0);
    signal b_s : signed(31 downto 0);

    -- O deslocamento usa SÓ os cinco bits baixos de `b`, como o RV32I manda.
    --
    -- `to_integer(unsigned(b(4 downto 0)))` — a conversão é explícita em três
    -- passos: recorta o vetor, interpreta como não sinalizado, converte para
    -- inteiro. Em Verilog isso é `b[4:0]` e pronto.
    signal desl : natural range 0 to 31;

begin

    a_u <= unsigned(a);
    b_u <= unsigned(b);
    a_s <= signed(a);
    b_s <= signed(b);
    desl <= to_integer(unsigned(b(4 downto 0)));

    -- O processo combinacional. `process(all)` é VHDL-2008 e equivale ao
    -- `always @(*)` do Verilog; antes de 2008 era preciso listar cada sinal à
    -- mão, e esquecer um dava um latch — o mesmo erro, com outra causa.
    process(all)
    begin
        case sel is
            -- `+` sobre `unsigned` descarta o transbordo porque o resultado é
            -- atribuído a um vetor da MESMA largura. É o que o RV32I manda, e
            -- é o mesmo silêncio do Verilog.
            when SEL_ADD  => y <= std_logic_vector(a_u + b_u);
            when SEL_SUB  => y <= std_logic_vector(a_u - b_u);

            when SEL_SLL  => y <= std_logic_vector(shift_left(a_u, desl));

            -- A comparação COM SINAL: os dois operandos são `signed`, e o
            -- compilador escolhe o `<` de `signed`. Comparar `a_s < b_u`
            -- seria ERRO DE COMPILAÇÃO, não um resultado errado.
            when SEL_SLT  =>
                if a_s < b_s then
                    y <= std_logic_vector(to_unsigned(1, 32));
                else
                    y <= std_logic_vector(to_unsigned(0, 32));
                end if;

            -- E a SEM sinal: os dois são `unsigned`, e o compilador escolhe o
            -- outro `<`. A diferença entre este ramo e o de cima é só o tipo
            -- dos sinais usados — não há conversão aplicada na expressão.
            when SEL_SLTU =>
                if a_u < b_u then
                    y <= std_logic_vector(to_unsigned(1, 32));
                else
                    y <= std_logic_vector(to_unsigned(0, 32));
                end if;

            when SEL_XOR  => y <= a xor b;

            -- `shift_right` sobre `unsigned`: preenche com ZERO.
            when SEL_SRL  => y <= std_logic_vector(shift_right(a_u, desl));

            -- `shift_right` sobre `signed`: replica o BIT DE SINAL.
            --
            -- Mesma grafia, tipos diferentes, funções diferentes. Em Verilog
            -- isto é `>>>` contra `>>`, e o `>>>` só é aritmético se o
            -- operando for sinalizado — o que compila igual nos dois casos.
            when SEL_SRA  => y <= std_logic_vector(shift_right(a_s, desl));

            when SEL_OR   => y <= a or b;
            when SEL_AND  => y <= a and b;

            -- `when others` é OBRIGATÓRIO em VHDL quando o `case` não cobre
            -- todos os valores possíveis do tipo — e `std_logic_vector(3
            -- downto 0)` tem 9^4 valores, não 16, porque `std_logic` inclui
            -- 'U', 'X', 'Z' e outros.
            --
            -- Então aqui o compilador EXIGE o ramo que o Verilog apenas
            -- recomenda. Omitir é erro, não latch silencioso.
            when others   => y <= (others => '0');
        end case;
    end process;

end architecture rtl;
