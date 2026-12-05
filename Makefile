# Makefile -- o BUILD do p09 como grafo de dependencias.
#
#     make          # constroi o que falta ou envelheceu
#     make -n       # mostra o que FARIA, sem fazer
#     make limpo
#
# ## O que este arquivo NAO faz, e por que isso e o conteudo dele
#
# Ele nao substitui o `verifica.sh`.
#
#   * um Makefile e bom em "o que depende de que, e o que refazer": e um grafo
#     com regras de reconstrucao;
#   * um Makefile e ruim em "afirme isto, e se falhar diga POR QUE". Nao tem
#     secoes, nao tem placar, nao distingue falha de pulo, e para no primeiro
#     erro -- o oposto do que uma suite quer, que e rodar tudo e relatar o
#     conjunto.
#
# Misturar os dois e o erro classico: um Makefile que testa vira um script de
# shell em sintaxe de Makefile, e perde as duas vantagens.
#
# ## Os `|` nas dependencias de diretorio
#
# `build` e `build/ghdl` sao dependencias de ORDEM APENAS (depois do `|`).
#
# Sem o `|`, o mtime do diretorio -- que muda a cada arquivo criado dentro
# dele -- faria todo alvo parecer velho, e o build nunca convergiria para
# "nothing to be done". E a armadilha mais comum de Makefile com diretorio de
# saida, e o sintoma e o oposto do que se quer: um build que se diz
# incremental e refaz tudo.

CASOS  ?= 3000

# ## `CC = gcc` e nao `CC ?= gcc`
#
# Eu escrevi `?=` aqui primeiro, e o `make -n` mostrou `cc -O2 ...` em vez de
# `gcc`. O `?=` so atribui se a variavel NAO estiver definida -- e o make
# PREDEFINE `CC = cc`, junto com `CXX`, `AR`, `RM` e outras. Entao o `?=`
# nessas variaveis e um no-op silencioso: parece declarar um padrao e nao
# declara nada.
#
# Aqui dava no mesmo por acidente, porque no Debian `cc` e um link para o gcc.
# Mas a suite exige gcc com `-Wall -Wextra` e saida vazia, e depender de um
# link do sistema para isso seria uma afirmacao sobre o compilador que o
# arquivo nao faz.
#
# `=` resolve e continua sobrescritivel na linha de comando (`make CC=clang`),
# porque variavel de linha de comando vence atribuicao de makefile.
CC     = gcc
CFLAGS = -O2 -Wall -Wextra
RV_AS  ?= riscv64-unknown-elf-as
RV_LD  ?= riscv64-unknown-elf-ld

.PHONY: all limpo incremental mutantes

# A ordem aqui e so de apresentacao: o make resolve o grafo.
all: build/referencia dados/casos.txt build/esperado.txt \
     build/tb_icarus build/ghdl/.analisado build/alu_asm.elf

build:
	mkdir -p build

build/ghdl: | build
	mkdir -p build/ghdl

build/referencia: c/referencia.c | build
	$(CC) $(CFLAGS) -o $@ $<

# Os casos sao GERADOS pela referencia, entao dependem dela: trocar o gerador
# invalida o corpus, e o grafo sabe disso. Num script, essa relacao existe
# apenas na cabeca de quem escreveu a ordem das linhas.
dados/casos.txt: build/referencia
	./build/referencia --gera $(CASOS) > $@

build/esperado.txt: build/referencia dados/casos.txt
	./build/referencia --roda dados/casos.txt > $@

build/tb_icarus: verilog/alu.v verilog/tb_alu.v | build
	iverilog -g2001 -o $@ $^

# ------------------------------------------------------------------- VHDL
#
# ## Por que um arquivo-selo, e nao `build/ghdl/tb_alu`
#
# Minha primeira versao desta regra tinha o alvo `build/ghdl/tb_alu` e a
# receita `ghdl -e ... -o $@`. Esta ERRADA duas vezes, e o `verifica.sh` ja
# dizia por que, no comentario da linha 129:
#
# este e o backend MCODE do GHDL, onde `ghdl -e` NAO produz binario -- ele
# so registra a elaboracao no diretorio de trabalho, e quem executa e
# `ghdl -r`. O `-o` nao tem o efeito que o nome sugere.
#
# A consequencia no Makefile e pior que o `-o` inutil: o alvo nomearia um
# arquivo que a receita NUNCA CRIA. E um alvo que nao aparece esta sempre
# velho, entao o VHDL seria reanalisado em toda invocacao -- destruindo em
# silencio justamente a propriedade incremental que este arquivo existe para
# declarar. O build continuaria "funcionando", e a unica coisa quebrada seria
# a afirmacao.
#
# O selo e a saida honesta: um arquivo que a receita cria de proposito para
# registrar "a analise desta versao dos fontes esta feita". A dependencia que
# interessa e a dos .vhd, e e ela que o selo carrega.
build/ghdl/.analisado: vhdl/alu.vhd vhdl/tb_alu.vhd | build/ghdl
	ghdl -a --std=08 --workdir=build/ghdl $^
	ghdl -e --std=08 --workdir=build/ghdl tb_alu
	touch $@

build/alu_asm.o: asm/alu.S | build
	$(RV_AS) -march=rv32i -mabi=ilp32 -o $@ $<

build/alu_asm.elf: build/alu_asm.o
	$(RV_LD) -m elf32lriscv -o $@ $<

limpo:
	rm -rf build

# ------------------------------------------------- as propriedades do grafo
#
# O shell fica nos scripts, e nao em linhas de receita, pelo motivo que o
# cabecalho deste arquivo da: um Makefile que testa vira um script de shell em
# sintaxe de Makefile. Aqui o Makefile declara o grafo e o script afirma
# propriedades dele.
incremental:
	@bash tools/mede_incremental.sh

mutantes:
	@bash tools/mutantes_make.sh
