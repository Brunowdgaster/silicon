-- tb_alu.vhd — lê os casos, aplica na ALU, imprime o resultado.
--
--     ghdl -a --std=08 vhdl/alu.vhd vhdl/tb_alu.vhd
--     ghdl -e --std=08 tb_alu
--     ./tb_alu -gCASOS=dados/casos.txt > build/saida_vhdl.txt
--
-- ## A leitura de arquivo em VHDL, que é o oposto da de Verilog
--
-- Verilog tem `$fscanf` com `%h`, que é C disfarçado. VHDL tem
-- `std.textio`, onde se lê uma LINHA inteira para um buffer e depois se
-- extrai campo a campo com `read` ou `hread`.
--
-- É mais verboso e tem uma propriedade que o Verilog não tem: cada `read`
-- devolve um booleano `good`, e ignorá-lo é um aviso do compilador. Em
-- Verilog, `$fscanf` devolve a contagem e ninguém é obrigado a olhar.
--
-- ## O genérico em vez de uma variável de ambiente
--
-- O caminho do arquivo entra por `generic`, passado na linha de comando com
-- `-gCASOS=...`. Verilog usa `$value$plusargs`, que é um mecanismo de
-- simulação; `generic` é parte da LINGUAGEM, e o mesmo mecanismo que
-- parametriza largura de barramento num projeto real.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_alu is
    generic (
        CASOS : string := "dados/casos.txt"
    );
end entity tb_alu;

architecture sim of tb_alu is

    signal a   : std_logic_vector(31 downto 0) := (others => '0');
    signal b   : std_logic_vector(31 downto 0) := (others => '0');
    signal sel : std_logic_vector(3 downto 0)  := (others => '0');
    signal y   : std_logic_vector(31 downto 0);

begin

    dut : entity work.alu
        port map (a => a, b => b, sel => sel, y => y);

    estimulo : process
        file fh         : text;
        variable estado : file_open_status;
        variable linha  : line;
        variable saida  : line;
        variable va     : std_logic_vector(31 downto 0);
        variable vb     : std_logic_vector(31 downto 0);
        variable vsel   : std_logic_vector(31 downto 0);
        variable ok     : boolean;
        variable n      : natural := 0;
    begin
        file_open(estado, fh, CASOS, read_mode);
        if estado /= open_ok then
            report "nao consegui abrir " & CASOS severity failure;
        end if;

        while not endfile(fh) loop
            readline(fh, linha);

            -- `hread` lê um valor hexadecimal. O terceiro argumento `ok` diz
            -- se a leitura deu certo -- e checá-lo é o que distingue "linha
            -- em branco no fim do arquivo" de "arquivo corrompido".
            --
            -- Sem a checagem, uma linha malformada deixaria `va` com o valor
            -- ANTERIOR e o teste compararia o caso errado, em silêncio.
            hread(linha, va, ok);
            next when not ok;
            hread(linha, vb, ok);
            next when not ok;

            -- O seletor é lido num vetor de 32 bits e recortado depois. Ler
            -- direto num vetor de 4 bits faria `hread` consumir só um dígito
            -- hexadecimal -- o que funcionaria aqui, e quebraria no dia em
            -- que o arquivo trouxesse `0D` em vez de `D`.
            hread(linha, vsel, ok);
            next when not ok;

            a   <= va;
            b   <= vb;
            sel <= vsel(3 downto 0);

            -- O `wait for` é obrigatório, pelo mesmo motivo do `#1` no
            -- testbench Verilog: atribuição a sinal em VHDL só tem efeito no
            -- próximo ciclo delta, e ler `y` imediatamente devolveria o
            -- resultado do caso ANTERIOR.
            --
            -- O sintoma seria uma saída deslocada em uma linha: todos os
            -- valores certos, todos no lugar errado.
            wait for 1 ns;

            -- `hwrite` com um vetor de 32 bits produz 8 dígitos hexadecimais
            -- MAIÚSCULOS. A referência em C imprime minúsculos, e o
            -- `python/compara.py` normaliza -- a alternativa seria mudar o
            -- formato de um dos dois, e nenhum dos dois formatos é mais
            -- correto que o outro.
            hwrite(saida, y);
            writeline(output, saida);
            n := n + 1;
        end loop;

        file_close(fh);

        if n = 0 then
            report "nenhum caso lido de " & CASOS severity failure;
        end if;

        -- `severity note` e não `failure`: o testbench terminou bem, e
        -- `failure` faria o GHDL sair com código diferente de zero.
        report "casos aplicados: " & integer'image(n) severity note;
        wait;
    end process;

end architecture sim;
