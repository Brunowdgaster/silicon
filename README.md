# silicon — a mesma ALU em Verilog, SystemVerilog e VHDL, comparada bit a bit

<!-- APRESENTACAO: gerado por p12-toolbelt/lua/apresenta.lua -->

## Sobre este repositório — **P09 de 14**

Este é o **projeto P09 — `silicon`**, o nono de **catorze** repositórios de um
portfólio cuja finalidade é demonstrar domínio do **maior número possível
de linguagens de programação** — hoje **102 linguagens distintas**, e cada
uma **verificada por execução**, não por aparecer numa lista.

O que isso quer dizer, concretamente: nenhuma linguagem entra na contagem
por ter um arquivo no repositório. Ela entra quando existe uma suíte que a
**roda** e compara o resultado com uma referência independente — e quando
essa suíte passa na integração contínua, numa máquina limpa. São
**121 de 132** itens feitos no conjunto.

O índice — o plano dos catorze projetos, o ambiente completo e a contagem
auditável — está em
**[poliglota](https://github.com/Brunowdgaster/poliglota)**, onde este repositório
aparece como **P09**.

### As oito linguagens deste projeto

- **Assembly RISC-V**
- **C**
- **Makefile**
- **Python**
- **SystemVerilog**
- **Tcl**
- **VHDL**
- **Verilog**

### As ferramentas usadas, e por quê

Hardware descrito em três linguagens, **simulado sem FPGA**. `iverilog` e
`verilator` simulam Verilog por dois caminhos independentes (dois simuladores
que podem discordar, e a discordância seria o achado), `ghdl` simula VHDL, e
`yosys` faz **prova formal de equivalência** por SAT — não comparação de
amostras, mas demonstração para **todas** as entradas. `tcl` dirige essa
prova, porque Tcl é a linguagem real de *tooling* de EDA.

Para o firmware: `gcc-riscv64-unknown-elf` compila e `qemu-user` **executa**
Assembly RISC-V na própria ISA. E `micropython` roda a mesma ALU no
interpretador que caberia num microcontrolador.

Toda ferramenta instalada para este portfólio está registrada no
**[AMBIENTE.md](https://github.com/Brunowdgaster/poliglota/blob/main/AMBIENTE.md)**
do índice — com versão, tamanho em disco, **o comando que a desinstala**
e o motivo de ela existir. **Nada foi pago**: a regra declarada do
portfólio é usar apenas o que é gratuito e sem cadastro.

### Como foi desenvolvido

4200 casos (5400 com o corpus completo), igualdade **exata** — a ALU é
inteira, e inteiro ou bate ou não bate. A referência é em C, e há uma segunda
em Python como **terceira voz**: se a referência em C tivesse um erro, as três
descrições de hardware poderiam concordar com ela e estarem todas erradas
juntas, com placar verde.

O corpus inclui **seletores inválidos de propósito** (`0x9`, `0xf`), e a
suíte **falha** se eles estiverem ausentes — porque o que a ALU faz diante de
uma operação *indefinida* também é parte da especificação, e hardware que faz
qualquer coisa ali é hardware não verificado.

O MicroPython trouxe o eixo que o plano pedia, em bytes: o idioma normal do
Python — acumular numa lista e `join` — **não cabe** no heap padrão
(`MemoryError` em **48.600 bytes**, numa máquina com gigabytes livres), e a
correção não foi aumentar o heap, foi trocar para fluxo.

O método é o mesmo nos catorze repositórios: **a afirmação
vem sempre com o comando que a verifica**. Quando uma ferramenta falta, a
suíte diz `pulado` em vez de passar em silêncio — e a variável de
ambiente **`P09_EXIGE=1`** transforma pulo em falha, que é o modo que a
integração contínua usa. *Verde porque a ferramenta faltou* não é verde.

<!-- FIM APRESENTACAO -->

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
## `micropython/` — o eixo produtividade↔controle, **medido em bytes**

O plano deste projeto diz que *"MicroPython e Arduino mostram o espectro
produtividade↔controle no mesmo periférico"*. Esse eixo é fácil de **descrever**
e quase nunca medido.

`micropython/alu.py` roda **sem uma alteração** no CPython e no MicroPython.
Isso não é elegância: é o que torna a comparação honesta — se fossem dois
arquivos, a diferença de memória poderia vir do código em vez do interpretador.

Os dois produzem saída **idêntica à referência em C**, bit a bit, nos 5400
casos — e idêntica entre si. Só depois disso os números abaixo significam algo:

| interpretador | pico de RSS | tempo | o binário instalado |
|---|---|---|---|
| CPython 3.14 | 10,1 MB | 0,07 s | **7,2 MB** |
| MicroPython 1.26 | **5,1 MB** | 0,19 s | **0,8 MB** |

Nove vezes menor, metade da memória, **seis vezes mais lento**. É o trade-off,
com número.

### Mas o achado não é a tabela

A primeira versão de `alu.py` acumulava os resultados numa lista e fazia
`join` no fim — o idioma normal em Python. No MicroPython:

```
MemoryError: memory allocation failed, allocating 48600 bytes
```

**Quarenta e oito mil bytes. Numa máquina com gigabytes livres.**

O heap do MicroPython é **fixo e pequeno por projeto**, e isso não é defeito do
porte Unix: é o ponto da linguagem, que existe para rodar onde há dezenas de
kilobytes.

E a correção **não foi aumentar o heap**. Foi trocar o idioma: escrever em
fluxo usa memória **constante**, independente do tamanho do corpus, e passa no
heap padrão.

`bash micropython/espectro.sh` mede as três coisas, e falha se qualquer uma
não se reproduzir:

| o que | resultado exigido |
|---|---|
| acumular, heap padrão | **tem de falhar** com `MemoryError` |
| em fluxo, **mesmo** heap | tem de passar, byte a byte com o C |
| acumular, `-X heapsize=64M` | tem de passar **com o mesmo resultado** |

O terceiro existe para separar as causas: se com heap grande o resultado fosse
*diferente*, a falha seria de **lógica** e não de memória, e o texto acima
estaria errado.

> **E num microcontrolador não existe `-X heapsize`.** A lição do eixo não é
> "MicroPython usa menos memória": é que a **mesma linguagem** obriga a um
> idioma diferente, e o código que funciona de um lado falha do outro.

### Uma correção minha, registrada

A primeira versão rejeitava seletor fora da tabela de 10 operações, e morreu na
linha 1001 do corpus com `sel desconhecido: 9`.

O corpus tem `0x9` e `0xf` **de propósito**: a referência em C devolve
`00000000` para eles, e o `exaustividade()` do `python/compara.py` **falha se
nenhum seletor inválido estiver presente** — porque o que a ALU faz diante de
uma operação **indefinida** também é parte da especificação, e hardware que faz
qualquer coisa ali é hardware não verificado.

**Minha validação era mais estrita que o spec e teria rejeitado o próprio
corpus de teste.**


## As ferramentas, o que cada uma faz e por que ela está aqui

Binários não cabem no git. Esta seção é o que permite reconstruir o ambiente.

| ferramenta | versão | o que faz | por que esta |
|---|---|---|---|
| **Icarus Verilog** | 12.0 | **interpreta** Verilog | simulador de referência do mundo livre; aceita Verilog-2001 estrito, que é o que `verilog/` usa |
| **Verilator** | 5.032 | **traduz** Verilog/SystemVerilog para C++ e compila | a única das três com suporte sério a SystemVerilog; e por ser outro mecanismo, serve de segunda opinião sobre o mesmo Verilog |
| **GHDL** | 5.0.1 | simula VHDL | o único simulador VHDL livre e completo |
| **GCC** | 13 | compila a referência | — |
| **GNU Make** | 4.3 | declara o **grafo de dependências** do build | a suíte é uma *sequência*; o grafo é a única forma de expressar que o corpus **depende do gerador** — e de **medir** que o build é incremental |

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

## Make: o build como grafo, e o erro de classe que a sequência escondia

O `verifica.sh` reconstruía tudo a cada execução, porque **um script é uma
sequência**. Isso funciona, e esconde um erro inteiro de classe:

```sh
./build/referencia --gera 3000 > dados/casos.txt      # linha 59
./build/referencia --roda dados/casos.txt > ...       # linha 60
```

O corpus **depende** do gerador — trocar `c/referencia.c` invalida
`dados/casos.txt`. Essa relação existia **só na ordem dessas duas linhas**, e
em lugar nenhum que uma ferramenta pudesse conferir. O sintoma, se a ordem
quebrasse, seria o pior possível: conferir a nova referência contra o corpus
**antigo** e passar.

O `Makefile` declara as arestas. O `tools/mede_incremental.sh` afirma três
propriedades delas com `make -n`, que imprime o plano **sem executar** — a
medição não cronometra nada, então não varia com a carga da máquina:

| propriedade | medido |
|---|---|
| com tudo em dia, o plano é **vazio** | o build converge |
| `touch verilog/alu.v` → só `iverilog` | nenhum `ghdl`, `gcc` ou `riscv64` |
| `touch c/referencia.c` → `--gera` **e** `--roda` | o corpus cai junto com o gerador |

### As três podem falhar — `make mutantes`

| mutante | derruba |
|---|---|
| **M1** tira o `\|` das dependências de diretório | a convergência |
| **M2** faz `build/referencia` depender de `verilog/alu.v` | o isolamento |
| **M3** tira a dependência do corpus no gerador | a transitividade |

> **M2 nasceu incapaz de mutar.** Eu o havia escrito ao contrário —
> `build/tb_icarus` passando a depender de `c/referencia.c`, `vhdl/alu.vhd` e
> `asm/alu.S`. A checagem continuou verde, **e estava certa**.
>
> Acrescentar dependências a um alvo faz **ele** ser refeito quando **elas**
> mudam; não faz as outras serem refeitas quando ele muda. Como os fontes
> extras eram mais velhos que o alvo, tocar `verilog/alu.v` seguia propondo só
> o `iverilog`.
>
> Eu havia mutado a aresta na **direção oposta à da afirmação**. É a terceira
> vez neste portfólio que uma mutação incapaz de mutar aparece, e as três só
> apareceram porque cada guarda tem de ser testada contra um defeito real.

### Dois defeitos que o Makefile tinha antes de rodar uma vez

**O alvo que a receita nunca cria.** Minha primeira regra de VHDL era
`build/ghdl/tb_alu:` com `ghdl -e ... -o $@`. O `verifica.sh` **já explicava**
por que está errado: este é o backend **MCODE**, onde `ghdl -e` não produz
binário — quem executa é `ghdl -r`.

O efeito no Makefile é pior que o `-o` inútil: um alvo que não aparece está
**sempre velho**, então o VHDL seria reanalisado em toda invocação — destruindo
**em silêncio** justamente a propriedade incremental que o arquivo existe para
declarar. O build continuaria "funcionando" e a única coisa quebrada seria a
afirmação. A saída é um **arquivo-selo**, `build/ghdl/.analisado`.

**`CC ?= gcc` é um no-op.** O `make -n` mostrou `cc -O2 ...`. O `?=` só atribui
se a variável não estiver definida — e o `make` **predefine `CC = cc`**, junto
com `CXX`, `AR` e `RM`. Dava no mesmo por acidente, porque no Debian `cc` é um
link para o gcc; mas a suíte exige gcc, e depender de um link do sistema para
isso seria uma afirmação que o arquivo não faz.

### O que o Makefile deliberadamente não faz

Ele **não substitui** o `verifica.sh`, e essa fronteira é o conteúdo:

- um Makefile é bom em *"o que depende de quê, e o que refazer"*;
- um Makefile é ruim em *"afirme isto, e se falhar diga **por quê**"* — não tem
  seções, não tem placar, não distingue falha de pulo, e **para no primeiro
  erro**, o oposto do que uma suíte quer.

Pelo mesmo motivo o shell das medições está em `tools/*.sh` e não em linhas de
receita: dentro de uma receita todo `$` dobra, toda linha precisa de `\` e o
shell troca a cada linha. **Um Makefile que testa vira um script de shell
escrito em sintaxe de Makefile, e perde as duas vantagens.**

## Assembly RV32I: a ISA como autoridade, e não mais um porte

As três descrições de hardware acima são conferidas contra
[`c/referencia.c`](c/referencia.c) — que é **uma leitura minha** da
especificação do RV32I. A referência em Python confere a em C, e as duas
concordam.

**Mas as duas são minhas.** Se eu tivesse lido a especificação errado, as
cinco concordariam e estariam erradas juntas. O projeto não tinha como notar.

É o mesmo problema que o Maxima resolveu no `p05-datalab`: **concordância não
é correção**, e comparar implementações entre si não diz qual delas é o
referencial.

Aqui a autoridade muda de natureza. Cada operação é executada pela
**instrução** correspondente:

| seletor | instrução | | seletor | instrução |
|---|---|---|---|---|
| `SEL_ADD` | `add` | | `SEL_XOR` | `xor` |
| `SEL_SUB` | `sub` | | `SEL_SRL` | `srl` |
| `SEL_SLL` | `sll` | | `SEL_SRA` | `sra` |
| `SEL_SLT` | `slt` | | `SEL_OR` | `or` |
| `SEL_SLTU` | `sltu` | | `SEL_AND` | `and` |

Sem emulação, sem aritmética equivalente, sem interpretação da especificação. E
o `qemu-riscv32` que executa é um emulador independente, escrito por outras
pessoas a partir da mesma especificação.

```
  executado: 4200 linhas
  assembly-rv32i   OK   4200 de 4200 identicos
```

Idêntico na primeira execução.

### O achado: a máscara de 5 bits está no silício

O RV32I manda que deslocamentos usem apenas `b[4:0]`. **Cada implementação
deste projeto paga isso de um jeito diferente:**

| | como paga |
|---|---|
| `c/referencia.c` | escreve `& 31` **à mão** — e não por elegância: `x << 32` é **comportamento indefinido** em C (em x86 a instrução mascara e devolve `x`, em ARM devolve zero) |
| Verilog e VHDL | escrevem `b[4:0]` explicitamente |
| `asm/alu.S` | **não escreve máscara nenhuma** |

Não é descuido. `sll rd, rs1, rs2` usa `rs2[4:0]` **por definição da
codificação da instrução**. A máscara não está no meu código porque está no
silício.

Das quatro implementações, esta é a única em que a regra **não precisa ser
reafirmada** — e é isso que a torna uma autoridade melhor que as outras três.

E a afirmação é **medida**, não lida na especificação:

```
ok    a mascara de 5 bits esta na ISA: escreve-la a mao nao muda nada,
      e o corpus tem 909 deslocamentos com b >= 32 para exerce-la
```

> Essa é uma mutação **positiva**: acrescentar a máscara à mão **não pode**
> mudar nada. Sem os 909 casos com `b ≥ 32`, o verde seria vazio — e a suíte
> conta esses casos em vez de supor que existem.

### As duas armadilhas de sinal, exercidas

| mutação | divergências |
|---|---|
| `srl` → `sra` | **134** de 4200 |
| `slt` → `sltu` | **173** de 4200 |

### Um comentário meu estava errado, e a mutação mostrou

Escrevi em `escreve_hex8` que usar `sra` em vez de `srl` faria todo valor
negativo sair como `ffffffff…`. Troquei, e a saída ficou **idêntica** nos 4200
casos.

O motivo é o `andi t0, t0, 0xF` seguinte: `sra` e `srl` diferem **só nos bits
que entram pela esquerda** — para um deslocamento de 28, dos bits 4 ao 31 — e
o `andi` descarta exatamente esses.

`srl` continua sendo o certo a escrever, porque a intenção é extrair um
*nibble*. Mas a mutação é **incapaz de mudar o resultado**, e por isso ela
**não está na suíte**: um verde que não pode ficar vermelho não é informação.

> Vale mais que a correção em si: eu escrevi um comentário confiante sobre
> comportamento de bit, e a única razão de ele não ter ficado no repositório
> como verdade foi **ter testado a afirmação em vez de confiar nela**.

### E o placar tinha um rótulo que envelheceu

Depois que o Assembly entrou, o placar passou a imprimir:

```
simulacoes: 5, sobre 3 linguagens (Verilog, SystemVerilog, VHDL)
```

**As duas metades ficaram falsas de uma vez.** O Assembly não é simulação da
minha descrição de hardware — é a ISA executando a própria instrução — e é uma
quarta linguagem.

O arquivo já tinha um comentário avisando desse risco exato: *"chamar quatro de
linguagens seria o rótulo correndo na frente do que foi medido"*. **O rótulo
envelheceu de todo jeito, porque era fixo no código.** Agora os dois números
são contados:

```
simulacoes de HDL: 4, sobre 3 linguagens (Verilog x2, SystemVerilog, VHDL)
execucao na ISA:   1 (Assembly RV32I, no qemu-riscv32)
```

### A guarda de buffer funcionou, e a lição foi não precisar dela

A primeira versão lia a entrada toda para um buffer de 1 MB, com uma guarda
que saía com código 70 se não couber.

**A guarda funcionou.** Na CI o `P09_CASOS` gera 51 200 casos — 1,38 MB — e o
programa disse exatamente isso:

```
  FALHA na execucao
      entrada maior que o buffer
```

Em vez de escrever fora do buffer e produzir lixo plausível, que é o que
acontece quando a verificação não está lá.

**Mas a guarda certa ali era não ter limite.** Aumentar o número só moveria a
parede, e o próximo `P09_CASOS` a encontraria de novo. Agora o programa
processa em **fluxo**: lê um pedaço, consome as linhas completas, move o resto
para o início, lê mais. Medido em três escalas:

| casos | resultado |
|---|---|
| 4 200 | idêntico |
| 52 400 | idêntico |
| 201 200 | idêntico |

Duas sutilezas que o fluxo obriga a tratar, e que a leitura-de-uma-vez
esconde:

- **`read` pode devolver menos do que foi pedido** sem que seja fim de
  arquivo. Tratar a primeira leitura como completa funciona na maioria dos
  casos e falha justamente nos arquivos grandes — o pior tipo de defeito para
  encontrar depois.
- **uma linha pode ficar partida entre duas leituras.** O laço garante
  `LINHA_MAX` bytes disponíveis antes de tocar nos campos; sem isso o sintoma
  apareceria como *valor hexadecimal errado*, e não como erro de I/O.

### Sem libc, e por quê

Não há `printf`, `fscanf` ou `malloc`. O programa fala com o kernel por
`ecall` (`a7` = 63 `read`, 64 `write`, 93 `exit`).

**Não é purismo.** Uma libc para `rv32` não está empacotada nesta distribuição:
o `gcc-riscv64-unknown-elf` traz newlib para *bare-metal*, e o
`riscv64-linux-gnu` só produz `rv64`. Escrever as syscalls à mão é o que torna
o programa executável pelo `qemu-riscv32` **sem nenhuma dependência
adicional** — e é por isso que a CI consegue rodá-lo.

Efeito colateral bom: o parser de hexadecimal e a formatação de saída são
código RV32I visível, não chamada de biblioteca. **O arquivo mede a linguagem,
não a libc.**

### E o `spike` não serviu

O `spike` é o simulador oficial da ISA e seria a escolha natural. O pacote
desta distribuição responde `--help` com **saída vazia** e **trava** se
chamado sem argumento — medido, e teve de ser morto depois de 10 minutos.

O `qemu-riscv32` já vem com `qemu-user`, executa o ELF32 estático direto, e é
igualmente independente do meu código. **A segunda escolha serviu melhor, e o
motivo está registrado em vez de a troca parecer arbitrária.**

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
