# silicon — a mesma ALU em Verilog, SystemVerilog e VHDL, comparada bit a bit

Três linguagens de descrição de hardware descrevem a **unidade
lógico-aritmética do RV32I**. Quatro simulações rodam os **mesmos 4200 casos**,
e cada saída é comparada com uma referência em C — **igualdade exata**, sem
tolerância, porque a ALU é inteira e inteiro ou bate ou não bate.

```
casos: 4200
referencia em C == referencia em Python  (duas linguagens, mesmo resultado)
verilog-icarus      OK   4200 de 4200 identicos
verilog-verilator   OK   4200 de 4200 identicos
systemverilog       OK   4200 de 4200 identicos
vhdl                OK   4200 de 4200 identicos

exaustividade OK: 10 seletores validos + invalidos presentes;
                  SLT/SLTU e SRL/SRA discordam em ao menos um caso
```

Nada aqui precisa de FPGA. **Tudo simula em CPU**, com ferramentas livres que
instalam em uma linha de `apt`.

O detalhe do que a ALU faz e por que ela é o começo certo está em
[`ALU.md`](ALU.md).

## As ferramentas, o que cada uma faz e por que ela está aqui

Binários não cabem no git. Esta seção é o que permite reconstruir o ambiente.

| ferramenta | versão | o que faz | por que esta |
|---|---|---|---|
| **Icarus Verilog** | 12.0 | **interpreta** Verilog | simulador de referência do mundo livre; aceita Verilog-2001 estrito, que é o que `verilog/` usa |
| **Verilator** | 5.032 | **traduz** Verilog/SystemVerilog para C++ e compila | a única das três com suporte sério a SystemVerilog; e por ser outro mecanismo, serve de segunda opinião sobre o mesmo Verilog |
| **GHDL** | 5.0.1 | simula VHDL | o único simulador VHDL livre e completo |
| **GCC** | 13 | compila a referência | — |

```bash
sudo apt-get install -y verilator iverilog ghdl gcc
./verifica.sh
```

### Por que Icarus *e* Verilator sobre o mesmo arquivo Verilog

De propósito, e é o ponto mais barato de valor do projeto.

São **dois mecanismos independentes**: o Icarus interpreta o Verilog
diretamente; o Verilator o traduz para C++ e compila. Se os dois concordam com
a referência, o resultado não depende de um simulador específico. Se
discordassem **entre si**, isso seria um achado sobre as ferramentas, e o
`verifica.sh` os nomeia separadamente (`verilog-icarus`, `verilog-verilator`)
para que a linha dissesse qual.

Concordaram nos 4200 casos.

## O que a comparação verifica, em três níveis

Um comparador ingênuo responde só ao primeiro.

### 1. As linhas batem?

`cmp` responde isso. É o nível que todo mundo faz.

### 2. A **contagem** bate?

Um simulador que parasse na linha 10 de 4200 produziria dez linhas corretas —
e um comparador escrito como `for a, b in zip(esperado, obtido)` daria
**10 de 10** e passaria, porque `zip` para no mais curto, em silêncio.

O `python/compara.py` confere o comprimento **antes** de comparar conteúdo.

### 3. O conjunto exercitou o que diz exercitar?

Se um dia o gerador parasse de emitir `SRA`, as quatro simulações continuariam
batendo — porque nenhuma seria testada naquilo. O conjunto teria encolhido, e
o placar continuaria verde.

A asserção de exaustividade exige:

* os dez seletores válidos presentes, **e** ao menos um inválido (que fixa o
  ramo `default`, cuja ausência inferiria *latch*);
* para `SLT`/`SLTU`: ao menos um caso onde as duas dariam **respostas
  diferentes**;
* para `SRL`/`SRA`: idem.

**A exigência de discordância é o ponto.** Testar `SLT` com `1 < 2` e `SLTU`
com `1 < 2` dá o mesmo resultado, e uma implementação que trocasse um pelo
outro passaria. O que separa os dois é um caso onde a resposta difere — e o
conjunto tem de conter um.

### E uma quarta, sobre a própria referência

Antes de comparar qualquer simulador, o `compara.py` roda **a ALU de novo, em
Python**, e confere contra a referência em C.

Não é redundância. Se a referência em C tivesse um erro, as três linguagens de
hardware poderiam concordar com ela e **todas estariam erradas juntas**, com o
placar verde. A versão em Python é escrita de forma deliberadamente diferente
— Python não tem inteiros de 32 bits, então cada operação leva máscara
explícita e o sinal é construído à mão. Um erro de raciocínio teria de se
repetir numa linguagem com outras regras para passar.

## A prova de que a comparação detecta alguma coisa

As seções acima afirmam que `$signed()` é necessário, que `>>>` sem ele é
deslocamento lógico, e que os 4200 casos pegam isso.

**Afirmar não é provar.** Um conjunto de testes que nunca viu uma
implementação errada não demonstrou que detecta erro nenhum — ele demonstrou
que quatro implementações corretas concordam, que é outra coisa.

`verilog/alu_defeituosa.v` é idêntica a `verilog/alu.v` exceto por duas
linhas:

```verilog
SEL_SLT:  y = (a < b) ? 32'd1 : 32'd0;     // faltou $signed() — vira SLTU
SEL_SRA:  y = a >>> desl;                  // faltou $signed() — vira SRL
```

Nenhuma das duas é erro de digitação. As duas são o que alguém escreve quando
sabe Verilog o suficiente para usar o operador certo, e não o suficiente para
saber que o operador sozinho não basta. **As duas compilam sem um único aviso
no Icarus e no Verilator** — medido, não suposto.

O `verifica.sh` roda essa ALU e o passo **passa quando a comparação falha**:

```
=== a ALU DEFEITUOSA -- esperada FALHAR ===
  OK     a defeituosa divergiu em 316 de 4200 casos
         (as duas armadilhas foram DETECTADAS pelo conjunto)
```

Se um dia ela passar, o passo falha com todas as letras: o conjunto de casos
deixou de separar certo de errado, e o verde dos outros quatro não significa
mais nada.

É a mesma asserção de divergência prevista que o
[`p11-chain`](https://github.com/Brunowdgaster/chain) usa — um teste que falha
se duas implementações **pararem** de discordar.

## O que cada linguagem recusa, que as outras deixam passar

Esta é a comparação que justifica escrever a mesma coisa três vezes.

### VHDL recusa o que Verilog aceita em silêncio

Em Verilog, todo vetor é **não sinalizado por padrão**, e `$signed()` é uma
conversão aplicada na expressão:

```verilog
y = $signed(a) >>> desl;   // aritmético
y = a >>> desl;            // LÓGICO — e compila igual, sem aviso
```

O operador `>>>` existe, parece aritmético, e **só é** aritmético se o
operando for sinalizado. É a armadilha mais fina do projeto.

Em VHDL, `signed` e `unsigned` são **tipos diferentes**. Não há um operador
que mude de sentido: há duas funções `shift_right` sobrecarregadas, e o
compilador escolhe pelo tipo. Misturar os dois é **erro de compilação**:

```vhdl
s < u    -- ERRO: no function declarations for operator "<"
```

O preço é a verbosidade: cada linha de `vhdl/alu.vhd` carrega uma conversão
que o Verilog não escreve.

### SystemVerilog recusa o que Verilog-2001 aceita

`always @(*)` não promete nada: se um ramo do `case` não atribuir a saída, o
sintetizador infere um **latch** e o bloco deixa de ser combinacional.

`always_comb` é uma **declaração verificada**: o compilador exige atribuição
em todo caminho. O `default` que `verilog/alu.v` tem por disciplina, o
SystemVerilog exige.

### E o que o SystemVerilog **não** consertou

`logic` continua não sinalizado por padrão. `$signed()` é tão necessário em
`systemverilog/alu.sv` quanto em `verilog/alu.v`.

**A armadilha do `>>>` sobreviveu a quinze anos de revisão da linguagem.**

## Os três defeitos que a construção encontrou

Registrados porque o sintoma, em todos os três, apontava para o lugar errado.

### 1. O formato dos casos era ambíguo, e só o VHDL recusou

O seletor cabe em um dígito hexadecimal, e a primeira versão o imprimia assim.
O Verilog leu sem reclamar — `%h` do `$fscanf` aceita quantos dígitos houver —
e os 4200 casos bateram **na primeira execução**.

O `hread` do VHDL exige que o número de dígitos **case com a largura do vetor
de destino**. Um dígito para um vetor de 32 bits faz a leitura falhar, o
testbench pulou todas as 4200 linhas, e a simulação terminou com:

```
nenhum caso lido de dados/casos.txt
```

O sintoma não menciona largura. Ele diz que o arquivo não tinha casos, quando
o arquivo tinha 84 KB e o Verilog acabara de ler os 4200 — o que faz a causa
parecer do VHDL, quando é **do formato**, e só uma das duas linguagens tinha o
rigor de recusar.

Oito dígitos em todos os campos tira a ambiguidade.

### 2. `ghdl -e` retornou 0 e não produziu binário

Nenhum erro, nenhum aviso, nenhum arquivo. O `-o` foi ignorado em silêncio.

A causa é o **backend**: este GHDL usa `mcode`, um JIT onde `-e` apenas prepara
e a execução é por `ghdl -r`. Com o backend LLVM ou GCC, `-e` produziria um
executável e o `-o` valeria.

A única pista está em `ghdl --version`, na linha `mcode JIT code generator`.

### 3. Um comentário impedia a compilação no Verilator

Todo arquivo deste portfólio começa com o comando de invocação num comentário.
Em SystemVerilog isso produziu:

```
%Error: Unknown verilator comment: '/*verilator --binary --timing ... */'
```

O Verilator trata **todo comentário cuja primeira palavra seja `verilator`**
como diretiva de lint. A mensagem converte `//` em `/* */` e devolve o texto
como diretiva malformada; a causa — "essa palavra é reservada em início de
comentário" — não aparece.

A correção é um `$ ` antes do comando. Icarus e GHDL aceitaram os mesmos
comentários: a diferença é **da ferramenta**, não da linguagem.

### E um quarto, que não é defeito do projeto

O Verilator gera um Makefile e chama o GNU Make, que **recusa construir em
caminho com espaço**:

```
verilated.mk:72: *** Unsupported: GNU Make cannot build in directories
containing spaces, build elsewhere: '.../para se gabar/...'.  Stop.
```

O caminho desta máquina tem espaços. O `verifica.sh` põe o diretório de objeto
fora (`P09_OBJDIR` o sobrescreve).

Essa mensagem é exemplar, e vale contrastá-la com as três de cima: ela diz a
causa, o limite e o que fazer. As outras três diziam que o arquivo estava
vazio, que nada aconteceu, e que um comentário era uma diretiva.

## Modo estrito

```bash
./verifica.sh                  # pula o que não estiver instalado
P09_EXIGE=1 ./verifica.sh      # pular passa a FALHAR — é o que a CI usa
P09_CASOS=50000 ./verifica.sh  # mais casos aleatórios (o padrão é 3000)
```

Sem `P09_EXIGE`, uma CI onde o GHDL não instalou mostraria `VHDL: pulado` num
relatório **verde** — e o projeto pareceria verificado com uma das três
linguagens sem rodar.

## O que este projeto NÃO afirma

Que o circuito é sintetizável, que caberia numa FPGA, ou quanto consumiria.
Nada aqui foi para hardware.

O que está provado é **equivalência funcional**, e agora em dois níveis que
não se confundem.

## Prova formal: de "concordaram" para "não existe caso em que discordem"

A simulação acima cobre 4200 vetores. É evidência forte com um teto conhecido:
ela diz que as implementações **concordaram nos casos que rodaram**, e nada
sobre os que não rodaram.

A ALU é **combinacional** — sem estado, sem relógio — e isso permite subir um
andar. O Yosys monta um *miter* (as duas implementações com as mesmas
entradas, e uma asserção de que as saídas coincidem) e entrega a um solver
SAT. Se o solver não acha modelo, **não existe entrada que as separe**:

```
ok     Verilog == SystemVerilog, PROVADO para todas as entradas
       6789 variaveis, 18751 clausulas -- cobre 2^68 combinacoes
```

2⁶⁸ é `2³² (a) × 2³² (b) × 2⁴ (sel)`. A simulação nunca chegaria lá.

### E o fluxo tem de reprovar a ALU defeituosa

Pelo mesmo motivo que o nível de simulação tem: um fluxo que aprova tudo
aprovaria também duas implementações corretas, e não teria provado nada. O
solver não só reprova — ele **exibe a entrada que separa**:

```
ok     a ALU defeituosa e REPROVADA -- o fluxo detecta
       in_a             7185  0x1c11
       in_b       -536863760  0xe0001bf0
       in_sel              2  0x2
```

`sel = 2` é **SLT**, `a` é positivo e `b` é negativo. O solver encontrou
sozinho exatamente a armadilha que o `alu_defeituosa.v` documenta —
`SLT` sem `$signed()` vira `SLTU`, e só casos com um operando negativo a
expõem. Ninguém escolheu esse vetor; ele caiu do SAT.

### Tcl, e por que ele não é enfeite aqui

O fluxo está em [`tcl/equivalencia.tcl`](tcl/equivalencia.tcl). Tcl é a língua
franca do ferramental de silício — Vivado, Quartus, Design Compiler, OpenROAD
e o próprio Yosys expõem o fluxo como comandos Tcl, e todo projeto de hardware
sério tem uma pasta de `.tcl` que ninguém ousa tocar.

Ele entra aqui fazendo o que faz na indústria: **dirigindo a ferramenta**. E
faz trabalho que um `yosys -s` não faria — lê o tamanho do problema SAT no log
e **recusa chamar de prova um problema que colapsou**.

#### Essa defesa existe porque o fluxo já passou verde provando nada

A primeira versão usava `prep -top miter` antes do `sat`, que é o que quase
todo tutorial mostra. Ela passou:

```
Import proof for assert: 1'1 when 1'1.
Solving problem with 2 variables and 4 clauses..
SAT proof finished - no model found: SUCCESS!
```

**Duas variáveis.** O `opt` dentro do `prep` reduziu os dois circuitos ao mesmo
grafo por *hashing* estrutural e dobrou a asserção para a constante 1 — o SAT
recebeu um problema trivial e o resolveu em nada.

Equivalência por hashing estrutural também é prova; o problema não é o
resultado. O problema é que **um miter mal construído — portas que não se
ligam — produziria exatamente o mesmo `SUCCESS!` vazio**, e o fluxo imprimiria
a mesma linha verde.

Trocar `prep` por `hierarchy` fez o caso bom passar a resolver 6789 variáveis,
em 0,25 s — não havia sequer motivo para o atalho. E o piso de cláusulas ficou
no script, verificado por mutação: reintroduzindo o `prep`, ele sai com código
1 dizendo `o Yosys disse SUCCESS com so 4 clausulas (piso: 1000)`.

#### Onze dos doze passes do Yosys somem no modo Tcl

`yosys -c` roda um Tcl de verdade, e `yosys -import` traz os passes para o
escopo global — mas **um built-in do Tcl ganha de um comando importado, sem
aviso**. Perguntando ao próprio Tcl com `info commands`:

| passe do Yosys | é built-in do Tcl? |
|---|---|
| `proc`, `rename`, `read`, `eval`, `trace`, `exec`, `history`, `info`, `split`, `select`, `stat` | **sim — o passe some** |
| `write` | não |

`proc` e `select` estão entre os passes mais usados do Yosys. E o erro não
menciona ofuscamento: `rename alu alu_v` devolveu
`can't rename "alu": command doesn't exist` — a mensagem do **`rename` do
Tcl**, falando de um comando Tcl que de fato não existe.

Por isso toda chamada no script usa a forma `yosys <passe>`.

### O VHDL fica de fora da prova, e isso está declarado

Trazer VHDL para o Yosys exigiria o `ghdl-yosys-plugin`, que não existe nesta
máquina:

```
ERROR: Can't load module `./ghdl': /usr/lib/yosys/plugins/ghdl.so:
cannot open shared object file
```

O VHDL continua no nível de **simulação**, onde sempre esteve. Apresentar um
nível como o outro é o único erro que este projeto não pode cometer.

## Estrutura

```
ALU.md                    a especificação e os quatro pares que decidem
c/referencia.c            a ALU em C + o gerador de casos (determinístico)
verilog/alu.v             Verilog-2001 estrito
verilog/tb_alu.v          testbench ($fscanf, disable)
systemverilog/alu.sv      a mesma ALU com always_comb e typedef enum
systemverilog/tb_alu.sv   testbench (break, string, logic)
vhdl/alu.vhd              VHDL-2008 (signed/unsigned como TIPOS)
vhdl/tb_alu.vhd           testbench (std.textio, generic)
python/compara.py         os três níveis + a terceira opinião sobre a referência
tcl/equivalencia.tcl      a prova formal (Yosys + SAT), dirigida por Tcl
verifica.sh               roda tudo; P09_EXIGE torna "pulado" em "falhou"
```
