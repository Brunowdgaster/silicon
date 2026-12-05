# alu.py -- a mesma ALU do RV32I, para rodar no MicroPython E no CPython.
#
#     micropython micropython/alu.py --roda dados/casos.txt
#     python3     micropython/alu.py --roda dados/casos.txt
#     micropython micropython/alu.py --limites
#
# ## Por que o MicroPython entra neste projeto
#
# O plano do P09 diz que "MicroPython e Arduino mostram o espectro
# produtividade -> controle no mesmo periferico". Entao o papel deste arquivo
# nao e ser uma quarta opiniao sobre a ALU -- o `python/compara.py` ja e a
# terceira, e repetir a mesma conta num quarto sotaque nao mediria nada.
#
# O papel e o EIXO: qual e o preco, em bytes e em tempo, de rodar a mesma
# logica no interpretador que cabe num microcontrolador. O
# `micropython/espectro.sh` mede, e os numeros vao para o README.
#
# ## Um arquivo, dois interpretadores -- de proposito
#
# Este arquivo roda sem alteracao no CPython e no MicroPython. Isso nao e
# elegancia: e o que torna a medicao honesta. Se fossem dois arquivos, a
# diferenca de RSS e de tempo poderia vir do codigo, e nao do interpretador.
#
# O preco e nao usar o que o MicroPython nao tem. Medido nesta versao
# (1.26.1, porte Unix): f-string FUNCIONA, `open()` funciona, `sys.argv`
# funciona, inteiro de precisao arbitraria funciona. O que NAO esta aqui e
# `argparse`, que o MicroPython nao traz -- os argumentos sao lidos a mao.
#
# ## E o detalhe que importa mais no embarcado do que aqui
#
# A ALU e de 32 bits e a mascara `& 0xFFFFFFFF` e obrigatoria em qualquer
# Python, porque `int` nao tem largura. Mas `a << 31` com `a = 0xFFFFFFFF` da
# 9.223.372.034.707.292.160 ANTES da mascara -- um numero que exige mais de 63
# bits de intermediario.
#
# O porte Unix do MicroPython tem precisao arbitraria e aguenta. Portes para
# microcontrolador podem ser compilados SEM ela, e ai o mesmo arquivo daria
# numero errado no deslocamento -- silenciosamente, porque o resultado
# mascarado continua parecendo um numero de 32 bits plausivel.
#
# O modo `--limites` imprime o que este interpretador realmente oferece, em
# vez de supor. Essa e a diferenca entre "roda no MicroPython" e "roda no
# MicroPython DESTA maquina".
import sys

SEL_NOME = {
    0x0: "ADD", 0x8: "SUB", 0x1: "SLL", 0x2: "SLT", 0x3: "SLTU",
    0x4: "XOR", 0x5: "SRL", 0xD: "SRA", 0x6: "OR", 0x7: "AND",
}

M = 0xFFFFFFFF


def com_sinal(x):
    return x - 0x100000000 if x & 0x80000000 else x


def alu(a, b, sel):
    """Identica em intencao a alu_py() do python/compara.py.

    Escrita separada de proposito: se eu importasse a de la, as duas
    concordariam por construcao e a execucao no MicroPython nao estaria
    verificando o interpretador -- so o `import`.
    """
    d = b & 31
    if sel == 0x0:
        return (a + b) & M
    if sel == 0x8:
        return (a - b) & M
    if sel == 0x1:
        return (a << d) & M
    if sel == 0x2:
        return 1 if com_sinal(a) < com_sinal(b) else 0
    if sel == 0x3:
        return 1 if a < b else 0
    if sel == 0x4:
        return a ^ b
    if sel == 0x5:
        return a >> d
    if sel == 0xD:
        return (com_sinal(a) >> d) & M
    if sel == 0x6:
        return a | b
    if sel == 0x7:
        return a & b
    return 0


def roda(caminho):
    """Roda o corpus escrevendo EM FLUXO, uma linha por vez.

    ## E AQUI ESTA O ACHADO DESTE ARQUIVO, e ele e sobre embarcado

    A primeira versao acumulava os resultados numa lista e fazia
    `"\n".join(saida)` no fim -- o idioma normal em CPython. No MicroPython,
    com 5400 casos:

        MemoryError: memory allocation failed, allocating 48600 bytes

    Quarenta e oito mil bytes. Numa maquina com gigabytes livres.

    O heap do MicroPython e FIXO e pequeno por projeto -- e isso nao e um
    defeito do porte Unix, e o ponto da linguagem: ele existe para rodar onde
    ha dezenas de kilobytes, nao gigabytes. O `-X heapsize=...` levanta o
    limite aqui, e num microcontrolador NAO HA esse `-X`.

    Entao a correcao nao foi aumentar o heap: foi trocar o idioma. Escrever em
    fluxo usa memoria CONSTANTE, independente do tamanho do corpus, e passa a
    rodar no heap padrao.

    Esse e o eixo "produtividade -> controle" que o plano do P09 pede, em
    forma concreta: a mesma logica, a mesma linguagem, e um idioma que
    funciona num lado e nao no outro. O `micropython/espectro.sh` mede os dois
    -- o que falha e o que passa -- em vez de so descrever.
    """
    fh = open(caminho)
    n = 0
    w = sys.stdout.write
    for linha in fh:
        n += 1
        partes = linha.split()
        if len(partes) != 3:
            if not partes:
                continue
            sys.stderr.write("ERRO: %s:%d nao tem tres campos" % (caminho, n))
            sys.stderr.write(chr(10))
            fh.close()
            return 1
        a = int(partes[0], 16)
        b = int(partes[1], 16)
        s = int(partes[2], 16)
        # SELETOR INVALIDO NAO E ERRO, e descobri isso do jeito certo: a
        # primeira versao rejeitava `sel` fora da tabela e morreu na linha
        # 1001 do corpus com "sel desconhecido: 9".
        #
        # O corpus tem 0x9 e 0xf DE PROPOSITO. A referencia em C devolve
        # 00000000 para eles, e o `exaustividade()` do python/compara.py FALHA
        # se nenhum seletor invalido estiver presente -- porque o que a ALU faz
        # diante de uma operacao INDEFINIDA tambem e parte da especificacao, e
        # hardware que faz qualquer coisa ali e hardware nao verificado.
        #
        # Minha validacao era mais estrita que o spec e teria rejeitado o
        # proprio corpus de teste.
        w("%08x" % alu(a, b, s))
        w(chr(10))
    fh.close()
    return 0


def acumula(caminho):
    """A versao que NAO cabe no heap padrao do MicroPython.

    Existe para que o achado acima seja MEDIDO e nao descrito. O
    `micropython/espectro.sh` roda esta funcao e exige que ela FALHE no
    MicroPython com heap padrao, e que a versao em fluxo passe -- se as duas
    passarem, o texto do cabecalho esta errado e o teste tem de dizer.
    """
    saida = []
    fh = open(caminho)
    for linha in fh:
        partes = linha.split()
        if len(partes) != 3:
            continue
        saida.append("%08x" % alu(int(partes[0], 16), int(partes[1], 16),
                                 int(partes[2], 16)))
    fh.close()
    sys.stdout.write(chr(10).join(saida))
    sys.stdout.write(chr(10))
    return 0



def limites():
    """O que ESTE interpretador oferece, medido e nao suposto."""
    out = sys.stdout.write
    out("interpretador: %s\n" % sys.implementation.name)
    try:
        v = sys.implementation.version
        out("versao: %s\n" % ".".join(str(x) for x in v))
    except AttributeError:
        out("versao: (nao exposta)\n")
    out("sys.maxsize: %d\n" % sys.maxsize)

    # A mascara de 32 bits depende de o intermediario caber. Se este
    # interpretador nao tiver precisao arbitraria, ESTA linha e a que mente.
    grande = 0xFFFFFFFF << 31
    out("0xFFFFFFFF << 31 = %d\n" % grande)
    esperado = 9223372034707292160
    out("  cabe sem perda? %s\n" % ("sim" if grande == esperado else "NAO"))
    out("  e mascarado: 0x%08x (esperado 0x80000000)\n" % (grande & M))

    # Precisao arbitraria de verdade, acima de 64 bits.
    p = 2 ** 70
    out("2**70 = %d\n" % p)
    out("  exato? %s\n" % ("sim" if p == 1180591620717411303424 else "NAO"))

    # Shift aritmetico sobre negativo -- o SRA depende disto.
    out("(-8) >> 1 = %d (esperado -4)\n" % ((-8) >> 1))

    if grande != esperado or p != 1180591620717411303424:
        out("\nATENCAO: este interpretador NAO tem precisao arbitraria.\n")
        out("A ALU daria numero errado no SLL, mascarado e plausivel.\n")
        return 1
    return 0


def main():
    args = sys.argv[1:]
    if "--limites" in args:
        return limites()
    if len(args) >= 2 and args[0] == "--acumula":
        return acumula(args[1])
    if len(args) >= 2 and args[0] == "--roda":
        return roda(args[1])
    sys.stderr.write("uso: alu.py --roda casos.txt | --limites\n")
    return 64


sys.exit(main())
