# alu.S -- a ALU do RV32I executada pelas INSTRUCOES RV32I de verdade.
#
#     riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -o build/alu.o asm/alu.S
#     riscv64-unknown-elf-ld -m elf32lriscv -o build/alu.elf build/alu.o
#     qemu-riscv32 build/alu.elf < dados/casos.txt > build/saida_asm.txt
#
# ## O que este arquivo acrescenta, e por que nao e mais um porte
#
# As tres descricoes de hardware deste projeto -- Verilog, SystemVerilog,
# VHDL -- sao conferidas contra `c/referencia.c`, que e uma leitura MINHA da
# especificacao do RV32I. A referencia em Python confere a em C, e as duas
# concordam.
#
# Mas as duas sao minhas. Se eu tivesse lido a especificacao errado, as cinco
# concordariam e estariam erradas juntas -- e o projeto nao tinha como notar.
# E o mesmo problema que o Maxima resolveu no p05-datalab: concordancia nao e
# correcao.
#
# Aqui a autoridade muda de natureza. Cada operacao e executada pela
# INSTRUCAO correspondente da ISA:
#
#     SEL_ADD  -> add      SEL_XOR  -> xor
#     SEL_SUB  -> sub      SEL_SRL  -> srl
#     SEL_SLL  -> sll      SEL_SRA  -> sra
#     SEL_SLT  -> slt      SEL_OR   -> or
#     SEL_SLTU -> sltu     SEL_AND  -> and
#
# Nao ha emulacao, nao ha aritmetica equivalente, nao ha interpretacao da
# especificacao. A resposta vem da ISA executando a propria instrucao -- e o
# `qemu-riscv32` que a executa e um emulador independente, escrito por outras
# pessoas, a partir da mesma especificacao.
#
# ## O achado que escrever isto revelou: a mascara dos 5 bits
#
# O RV32I manda que os deslocamentos usem apenas `b[4:0]`. Cada implementacao
# deste projeto paga isso de um jeito:
#
#   * `c/referencia.c` escreve `& 31` A MAO -- e nao por elegancia, mas porque
#     `x << 32` e COMPORTAMENTO INDEFINIDO em C: em x86 a instrucao mascara e
#     devolve `x`, em ARM devolve zero;
#   * o Verilog e o VHDL escrevem `b[4:0]` explicitamente, porque um
#     deslocamento por 32 num vetor de 32 bits e um resultado que o
#     simulador tem de definir;
#   * este arquivo NAO escreve mascara nenhuma.
#
# Nao e descuido: `sll rd, rs1, rs2` usa `rs2[4:0]` por definicao da
# CODIFICACAO da instrucao. A mascara nao esta no meu codigo porque ela esta
# no silicio. Das quatro implementacoes, esta e a unica em que a regra nao
# precisa ser reafirmada -- e e isso que torna ela uma autoridade melhor que
# as outras tres.
#
# ## Sem libc, de proposito
#
# Nao ha `printf`, nao ha `fscanf`, nao ha `malloc`. O programa fala com o
# kernel por `ecall`:
#
#     a7 = 63 (read), 64 (write), 93 (exit)
#
# Isso nao e purismo. Uma libc para rv32 nao esta empacotada nesta
# distribuicao -- o `gcc-riscv64-unknown-elf` traz newlib para bare-metal, e o
# `riscv64-linux-gnu` so produz rv64. Escrever as syscalls a mao e o que torna
# o programa executavel pelo `qemu-riscv32` SEM nenhuma dependencia
# adicional, e e por isso que a CI consegue roda-lo.
#
# E tem um efeito colateral bom: o parser de hexadecimal e a formatacao de
# saida sao codigo RV32I visivel, e nao uma chamada de biblioteca. O arquivo
# mede a linguagem, nao a libc.

    .equ SYS_READ,  63
    .equ SYS_WRITE, 64
    .equ SYS_EXIT,  93

    .equ SEL_ADD,  0x0
    .equ SEL_SLL,  0x1
    .equ SEL_SLT,  0x2
    .equ SEL_SLTU, 0x3
    .equ SEL_XOR,  0x4
    .equ SEL_SRL,  0x5
    .equ SEL_OR,   0x6
    .equ SEL_AND,  0x7
    .equ SEL_SUB,  0x8
    .equ SEL_SRA,  0xD

    # Buffers de TRABALHO, e nao de arquivo inteiro.
    #
    # A primeira versao lia a entrada toda para um buffer de 1 MB, com uma
    # guarda que saia com codigo 70 se nao couber. A guarda funcionou: na CI o
    # `P09_CASOS` gera 51200 casos, que dao 1,38 MB, e o programa disse
    # `entrada maior que o buffer` em vez de escrever fora dele.
    #
    # Mas a guarda certa ali seria nao ter limite. Aumentar o numero so moveria
    # a parede, e o proximo `P09_CASOS` a encontraria de novo. Agora o programa
    # processa em FLUXO: le um pedaco, consome as linhas completas, move o resto
    # para o inicio e le mais. O tamanho do arquivo deixou de importar.
    #
    # 64 KB da ~2400 linhas por leitura, e a saida e descarregada quando falta
    # espaco. Nenhum dos dois numeros aparece em afirmacao nenhuma do projeto.
    .equ TAM_ENT, 65536
    .equ TAM_SAI, 65536
    .equ LINHA_MAX, 64            # folga sobre os 27 bytes de uma linha

    .section .bss
    .align 4
entrada:
    .space TAM_ENT
saida:
    .space TAM_SAI

    .section .rodata
hexdig:
    .ascii "0123456789abcdef"

    .section .text
    .globl _start

# ---------------------------------------------------------------------------
# _start
# ---------------------------------------------------------------------------
_start:
    la      s0, entrada           # cursor de leitura
    la      s1, entrada           # fim dos dados validos
    la      s3, saida             # cursor de saida
    mv      s9, zero              # 0 = ainda ha o que ler; 1 = fim de arquivo
    jal     enche

# ---------------------------------------------------------------------------
# laco principal: uma linha = tres campos de 8 digitos hexadecimais
# ---------------------------------------------------------------------------
proxima_linha:
    # Garante LINHA_MAX bytes disponiveis antes de tocar nos campos. Sem isso,
    # uma linha partida entre duas leituras seria lida pela metade -- e o
    # sintoma apareceria como valor hexadecimal errado, nao como erro de I/O.
    sub     t0, s1, s0
    li      t1, LINHA_MAX
    bgeu    t0, t1, linha_pronta
    bnez    s9, linha_pronta      # fim de arquivo: o que sobrou e o que ha
    jal     enche
linha_pronta:
    bgeu    s0, s1, fim           # entrada esgotada

    # Descarrega a saida se faltar espaco para esta linha (9 bytes).
    la      t0, saida
    li      t1, TAM_SAI
    add     t0, t0, t1
    sub     t0, t0, s3
    li      t1, 16
    bgeu    t0, t1, espaco_ok
    jal     descarrega
espaco_ok:

    # Pula espaco em branco e fins de linha. Tolerar isso aqui, em vez de
    # assumir exatamente um separador, e o que faz o programa ler o mesmo
    # arquivo que o `%h` do Verilog e o `hread` do VHDL leem.
    lbu     t0, 0(s0)
    li      t1, ' '
    beq     t0, t1, pula_um
    li      t1, '\n'
    beq     t0, t1, pula_um
    li      t1, '\r'
    beq     t0, t1, pula_um
    li      t1, '\t'
    beq     t0, t1, pula_um
    j       le_campos
pula_um:
    addi    s0, s0, 1
    j       proxima_linha

le_campos:
    jal     le_hex
    mv      s4, a0                # a
    jal     pula_espaco
    jal     le_hex
    mv      s5, a0                # b
    jal     pula_espaco
    jal     le_hex
    mv      s6, a0                # seletor

    # ---- A ALU, com as INSTRUCOES de verdade -----------------------------
    #
    # Nenhuma mascara de 5 bits aparece nos deslocamentos abaixo, e isso e
    # correto por definicao da codificacao: `sll`, `srl` e `sra` usam
    # `rs2[4:0]`. A regra esta na ISA, nao neste arquivo.
    mv      a0, s4
    mv      a1, s5

    li      t0, SEL_ADD
    beq     s6, t0, op_add
    li      t0, SEL_SUB
    beq     s6, t0, op_sub
    li      t0, SEL_SLL
    beq     s6, t0, op_sll
    li      t0, SEL_SLT
    beq     s6, t0, op_slt
    li      t0, SEL_SLTU
    beq     s6, t0, op_sltu
    li      t0, SEL_XOR
    beq     s6, t0, op_xor
    li      t0, SEL_SRL
    beq     s6, t0, op_srl
    li      t0, SEL_SRA
    beq     s6, t0, op_sra
    li      t0, SEL_OR
    beq     s6, t0, op_or
    li      t0, SEL_AND
    beq     s6, t0, op_and

    # O MESMO `default` da referencia em C e do Verilog: zero. La ele evita
    # inferir latch; aqui ele e a unica resposta definida para um seletor que
    # a ALU nao implementa, e os casos 0x0d... nao, 0x0f e 0x09 do corpus
    # existem exatamente para fixa-lo.
    mv      a2, zero
    j       emite

op_add:  add  a2, a0, a1
         j    emite
op_sub:  sub  a2, a0, a1
         j    emite
op_sll:  sll  a2, a0, a1
         j    emite
op_slt:  slt  a2, a0, a1
         j    emite
op_sltu: sltu a2, a0, a1
         j    emite
op_xor:  xor  a2, a0, a1
         j    emite
op_srl:  srl  a2, a0, a1
         j    emite
op_sra:  sra  a2, a0, a1
         j    emite
op_or:   or   a2, a0, a1
         j    emite
op_and:  and  a2, a0, a1

emite:
    mv      a0, a2
    jal     escreve_hex8
    li      t0, '\n'
    sb      t0, 0(s3)
    addi    s3, s3, 1
    j       proxima_linha

fim:
    jal     descarrega
saiu:
    li      a7, SYS_EXIT
    mv      a0, zero
    ecall

# ---------------------------------------------------------------------------
# enche -- move o resto nao consumido para o inicio e le mais
#
# `read` pode devolver MENOS do que foi pedido mesmo sem fim de arquivo, e o
# laco e obrigatorio: tratar a primeira leitura como completa funciona na
# maioria dos casos e falha justamente nos arquivos grandes -- que e o pior
# tipo de defeito para encontrar depois.
#
# Preserva ra em s11, porque e chamada de dentro do laco principal.
# ---------------------------------------------------------------------------
enche:
    mv      s11, ra
    # move [s0, s1) para o inicio do buffer
    la      t0, entrada
    beq     s0, t0, ench_le       # ja esta no inicio
ench_move:
    bgeu    s0, s1, ench_fim_move
    lbu     t1, 0(s0)
    sb      t1, 0(t0)
    addi    s0, s0, 1
    addi    t0, t0, 1
    j       ench_move
ench_fim_move:
    mv      s1, t0
    la      s0, entrada
ench_le:
    # le enquanto houver espaco e dados
    la      t0, entrada
    li      t1, TAM_ENT
    add     t0, t0, t1            # fim do buffer
    sub     a2, t0, s1            # espaco livre
    beqz    a2, ench_volta
    li      a7, SYS_READ
    mv      a0, zero
    mv      a1, s1
    ecall
    blez    a0, ench_eof
    add     s1, s1, a0
    j       ench_le
ench_eof:
    li      s9, 1
ench_volta:
    mv      ra, s11
    ret

# ---------------------------------------------------------------------------
# descarrega -- escreve [saida, s3) e volta o cursor ao inicio
#
# `write` tambem pode escrever menos do que foi pedido.
# ---------------------------------------------------------------------------
descarrega:
    mv      s11, ra
    la      s8, saida
desc_mais:
    bgeu    s8, s3, desc_fim
    li      a7, SYS_WRITE
    li      a0, 1
    mv      a1, s8
    sub     a2, s3, s8
    ecall
    blez    a0, desc_erro
    add     s8, s8, a0
    j       desc_mais
desc_fim:
    la      s3, saida
    mv      ra, s11
    ret
desc_erro:
    li      a7, SYS_EXIT
    li      a0, 74
    ecall

# ---------------------------------------------------------------------------
# pula_espaco -- avanca s0 sobre separadores
# ---------------------------------------------------------------------------
pula_espaco:
    lbu     t0, 0(s0)
    li      t1, ' '
    beq     t0, t1, pe_avanca
    li      t1, '\t'
    beq     t0, t1, pe_avanca
    ret
pe_avanca:
    addi    s0, s0, 1
    j       pula_espaco

# ---------------------------------------------------------------------------
# le_hex -- le OITO digitos hexadecimais de s0 e devolve o valor em a0
#
# Oito exatos, e nao "quantos houver". O comentario em c/referencia.c conta
# que o formato ambiguo de um digito fez o `hread` do VHDL recusar o arquivo
# inteiro, com um sintoma que nao mencionava largura. Ler exatamente oito aqui
# e a mesma disciplina.
# ---------------------------------------------------------------------------
le_hex:
    mv      a0, zero
    li      t2, 8
lh_laco:
    beqz    t2, lh_fim
    lbu     t0, 0(s0)
    addi    s0, s0, 1
    # digito: '0'..'9' -> t0-48 ; 'a'..'f' -> t0-87
    li      t1, '9'
    bgtu    t0, t1, lh_letra
    addi    t0, t0, -48
    j       lh_acumula
lh_letra:
    addi    t0, t0, -87
lh_acumula:
    slli    a0, a0, 4
    or      a0, a0, t0
    addi    t2, t2, -1
    j       lh_laco
lh_fim:
    ret

# ---------------------------------------------------------------------------
# escreve_hex8 -- grava a0 como OITO digitos hexadecimais em s3
#
# Do digito mais significativo para o menos, com `srl` (logico, nao
# aritmetico).
#
# A primeira versao deste comentario afirmava que usar `sra` aqui poria uns a
# esquerda e o resultado sairia como `ffffffff...` para qualquer valor com o
# bit 31 ligado. ISSO ESTA ERRADO, e foi um teste de mutacao que mostrou:
# troquei `srl` por `sra` e a saida ficou IDENTICA nos 4200 casos.
#
# O motivo e o `andi t0, t0, 0xF` da linha seguinte. `sra` e `srl` diferem
# apenas nos bits que entram pela ESQUERDA -- para um deslocamento de 28, isso
# e dos bits 4 ao 31 -- e o `andi` descarta exatamente esses. Os quatro bits
# que sobram sao os mesmos nas duas instrucoes.
#
# `srl` continua sendo o certo a escrever, porque a intencao e extrair um
# nibble e nao propagar sinal. Mas a mutacao e INCAPAZ de mudar o resultado, e
# por isso ela nao esta na suite: um verde que nao pode ficar vermelho nao e
# informacao.
#
# Vale mais que a correcao: eu escrevi um comentario confiante sobre
# comportamento de bit, e a unica razao de ele nao ter ficado no repositorio
# como verdade foi ter testado a afirmacao em vez de confiar nela.
# ---------------------------------------------------------------------------
escreve_hex8:
    li      t2, 28                # deslocamento inicial
    la      t3, hexdig
eh_laco:
    srl     t0, a0, t2
    andi    t0, t0, 0xF
    add     t1, t3, t0
    lbu     t1, 0(t1)
    sb      t1, 0(s3)
    addi    s3, s3, 1
    addi    t2, t2, -4
    bgez    t2, eh_laco
    ret
