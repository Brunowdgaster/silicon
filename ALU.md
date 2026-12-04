# A ALU do RV32I, e por que ela é o começo certo

Este projeto escreve **a mesma unidade lógico-aritmética** em Verilog,
SystemVerilog e VHDL, simula as três, e compara a saída de cada uma contra uma
referência em C — **bit a bit, em dezenas de milhares de casos**.

Nada aqui precisa de FPGA. As três simulam em CPU: Verilog e SystemVerilog com
Verilator e Icarus, VHDL com GHDL.

E acima da simulação há um segundo nível, que não é uma simulação melhor — é
outra coisa:

| nível | o que cobre | implementações |
|---|---|---|
| **simulação** | os vetores que rodaram (4200) | Verilog, SystemVerilog, VHDL |
| **prova formal** | **todas as 2⁶⁸ entradas** | Verilog, SystemVerilog |

2⁶⁸ é `2³² (a) × 2³² (b) × 2⁴ (sel)`. Nenhuma simulação chega lá, e é por isso
que os dois níveis não se misturam: o primeiro diz *"concordaram nos casos que
vimos"*, o segundo diz *"não existe caso em que discordem"*.

A ponte entre os dois é a ALU ser **combinacional**. Sem estado e sem relógio,
o Yosys monta um *miter* — as duas implementações com as mesmas entradas e uma
asserção de que as saídas coincidem — e entrega a um solver SAT. Se não há
modelo, não há entrada que as separe.

O fluxo é dirigido por **Tcl** (`tcl/equivalencia.tcl`), que é a língua do
ferramental de silício: Vivado, Quartus, OpenROAD e o próprio Yosys expõem o
fluxo como comandos Tcl.

> **O VHDL fica de fora da prova**, e isso é limitação declarada: trazer VHDL
> para o Yosys exigiria o `ghdl-yosys-plugin`, que não existe nesta máquina.
> Ele continua no nível de simulação, onde sempre esteve.

## Por que a ALU antes do processador

O plano original diz "CPU RISC-V em Verilog rodando a VM do P01". A ALU é o
primeiro bloco dele, e começar por ela é uma decisão, não uma redução:

* ela é **combinacional** — sem estado, sem relógio, sem reset. Toda saída é
  função apenas das entradas, o que torna a comparação com uma referência em C
  **exaustiva no sentido que importa**: dado o mesmo par de operandos e a
  mesma operação, só existe uma resposta certa;
* ela é onde mora a distinção **sinalizado contra não-sinalizado**, que é o
  tema recorrente deste portfólio — o `SDIV`/`SMOD` do
  [`p11-chain`](https://github.com/Brunowdgaster/chain), a divisão inteira
  silenciosa do SQLite no
  [`p13-legacy-bridge`](https://github.com/Brunowdgaster/legacy-bridge), o
  `//` do Vyper que parece Python e não é;
* e um erro nela é **invisível** até um programa específico rodar. Um
  processador com a ALU errada passa em quase todo teste.

O núcleo sequencial vem depois, e vem com a ALU já provada embaixo.

## As dez operações

O RV32I define estas, e a ALU recebe `a`, `b` (32 bits cada) e um seletor:

| seletor | operação | o que faz |
|---|---|---|
| `0000` | `ADD` | `a + b`, com transbordo descartado |
| `1000` | `SUB` | `a - b`, idem |
| `0001` | `SLL` | desloca `a` à esquerda por `b[4:0]` |
| `0010` | `SLT` | `1` se `a < b` **com sinal**, senão `0` |
| `0011` | `SLTU` | `1` se `a < b` **sem sinal**, senão `0` |
| `0100` | `XOR` | `a ^ b` |
| `0101` | `SRL` | desloca à direita, **enchendo com zero** |
| `1101` | `SRA` | desloca à direita, **replicando o bit de sinal** |
| `0110` | `OR` | `a \| b` |
| `0111` | `AND` | `a & b` |

Os códigos não são arbitrários: são `{funct7[5], funct3}` do próprio RV32I, o
que permite ligar esta ALU a um decodificador real sem tradução.

## Os quatro pares que decidem se a implementação está certa

Uma ALU que erre qualquer um destes passa em testes superficiais e falha em
programas reais.

### 1. `SLT` contra `SLTU`

```
a = 0xFFFFFFFF   b = 0x00000001
SLT  → 1    (como sinalizado, a = -1, e -1 < 1)
SLTU → 0    (como não sinalizado, a = 4294967295, e isso não é < 1)
```

A **mesma** comparação de bits dá respostas opostas. Em Verilog, isso depende
de declarar `signed`; esquecer a palavra dá `SLTU` em lugar de `SLT`, **sem
aviso de compilação**.

### 2. `SRL` contra `SRA`

```
a = 0x80000000   b = 4
SRL → 0x08000000   (entra zero)
SRA → 0xF8000000   (replica o bit de sinal)
```

Em VHDL são duas funções com nomes diferentes (`shift_right` sobre `unsigned`
contra `signed`), o que torna o erro difícil. Em Verilog são **dois
operadores parecidos**, `>>` e `>>>`, e o segundo só é aritmético se o
operando for declarado `signed`.

> Então `a >>> 4` com `a` não sinalizado é **deslocamento lógico**, apesar do
> operador parecer aritmético. É a armadilha mais fina do conjunto.

### 3. O deslocamento usa só cinco bits de `b`

```
a = 0x00000001   b = 0x00000020   (32 decimal)
SLL → 0x00000001   e NÃO 0
```

O RV32I manda usar `b[4:0]`, então deslocar por 32 é deslocar por **zero**.
Uma implementação que use `b` inteiro produz zero, e o erro só aparece quando
um programa desloca por um valor grande.

Em C isso é pior: `x << 32` com `x` de 32 bits é **comportamento
indefinido** — a referência precisa mascarar explicitamente, e o
`c/referencia.c` o faz com um comentário.

### 4. `ADD` e `SUB` descartam o transbordo em silêncio

O RV32I **não** sinaliza transbordo em `ADD`. `0x7FFFFFFF + 1` é
`0x80000000`, e nada acontece — ao contrário do Solidity 0.8 e do Vyper, que
revertem.

Isso é escolha de arquitetura, não descuido: detecção de transbordo em RISC-V
é feita com uma comparação explícita depois, e o teste
`casos_dirigidos` fixa esse comportamento para que nenhuma implementação
"conserte" o que não está quebrado.

## Como a comparação é feita

| etapa | ferramenta |
|---|---|
| Verilog → simulação | **Verilator** (compila para C++) e **Icarus** (interpreta) |
| SystemVerilog → simulação | Verilator |
| VHDL → simulação | **GHDL** |
| a referência | C, em `c/referencia.c` |

Cada simulação lê um arquivo de casos (`a`, `b`, seletor), escreve o resultado
em texto, e o `python/compara.py` confere **linha a linha** contra a saída da
referência. Igualdade exata — não há tolerância aqui, porque não há ponto
flutuante: a ALU é inteira, e inteiro ou bate ou não bate.

### Verilator *e* Icarus para o mesmo Verilog

De propósito. São dois simuladores independentes: o Verilator traduz para C++ e
compila; o Icarus interpreta o Verilog diretamente. Se os dois concordarem com
a referência, o resultado não depende de um simulador específico — e se
discordarem **entre si**, isso é um achado sobre as ferramentas, não sobre o
código.

## O que este projeto NÃO afirma

Que o circuito é sintetizável, ou que caberia numa FPGA, ou quanto ele
consumiria. Nada aqui foi para hardware. O que está provado é **equivalência
funcional** entre três linguagens de descrição de hardware e uma referência em
software — que é exatamente o que um simulador pode provar, e nada além.
