#!/usr/bin/env python3
"""compara.py — confere a saida de um simulador contra a referencia em C.

    python3 python/compara.py dados/casos.txt build/esperado.txt \
        verilog=build/saida_icarus.txt vhdl=build/saida_vhdl.txt

## As tres perguntas, que sao diferentes

Um comparador ingenuo responde so a primeira:

  1. **As linhas batem?**  `cmp` ja responde isso.
  2. **A contagem bate?**  Um simulador que parasse na linha 10 de 4200
     produziria 10 linhas iguais, e `cmp` com `diff` acusaria -- mas um
     comparador escrito como `for a, b in zip(x, y)` daria 10/10 e passaria.
     `zip` para no mais curto, em silencio.
  3. **O conjunto exercitou o que diz exercitar?**  Se um dia o gerador
     parasse de emitir `SRA`, as tres implementacoes continuariam batendo --
     porque nenhuma seria testada naquilo. O conjunto de testes teria
     encolhido, e o placar continuaria verde.

A terceira e a que este arquivo acrescenta, e e a mesma licao do
`p05-datalab`: a asercao de exaustividade separa "as implementacoes
concordam" de "a comparacao cobriu o que importa".

## O que a terceira exige, em concreto

* todos os dez seletores validos do RV32I presentes, **e** ao menos um
  invalido (que fixa o `default` das quatro implementacoes);
* para `SLT`/`SLTU`: ao menos um caso onde as duas **discordam** -- senao o
  par nao estaria sendo distinguido;
* para `SRL`/`SRA`: idem.

A exigencia de DISCORDANCIA e o ponto. Testar `SLT` com `1 < 2` e testar
`SLTU` com `1 < 2` da o mesmo resultado nos dois, e uma implementacao que
trocasse um pelo outro passaria. O que separa os dois e um caso onde a
resposta difere -- e o conjunto tem de conter um.
"""
import sys
from collections import Counter

SEL_NOME = {
    0x0: "ADD", 0x8: "SUB", 0x1: "SLL", 0x2: "SLT", 0x3: "SLTU",
    0x4: "XOR", 0x5: "SRL", 0xD: "SRA", 0x6: "OR", 0x7: "AND",
}


def le_casos(caminho):
    casos = []
    with open(caminho) as fh:
        for n, linha in enumerate(fh, 1):
            partes = linha.split()
            if len(partes) != 3:
                sys.exit(f"ERRO: {caminho}:{n} nao tem tres campos: {linha!r}")
            a, b, s = (int(p, 16) for p in partes)
            casos.append((a, b, s))
    return casos


def le_saida(caminho):
    # `.lower()` normaliza o hexadecimal: o `hwrite` do VHDL produz
    # MAIUSCULAS e o `printf` do C produz minusculas. Nenhum dos dois formatos
    # e mais correto -- a normalizacao mora aqui para que nenhuma das duas
    # linguagens tenha de distorcer sua saida natural.
    with open(caminho) as fh:
        return [l.strip().lower() for l in fh if l.strip()]


def alu_py(a, b, sel):
    """A ALU de novo, em Python -- como TERCEIRA opiniao sobre a referencia.

    Nao e redundancia. Se a referencia em C tivesse um erro, as tres
    implementacoes de hardware poderiam concordar com ela e todas estariam
    erradas juntas -- e o placar seria verde.

    Esta versao e escrita de forma DELIBERADAMENTE diferente: Python nao tem
    inteiros de 32 bits, entao cada operacao precisa de mascara explicita, e
    o sinal precisa ser construido a mao. Um erro de raciocinio que escapasse
    em C teria de se repetir aqui, numa linguagem com outras regras, para
    passar despercebido.
    """
    M = 0xFFFFFFFF
    d = b & 31

    def com_sinal(x):
        return x - 0x100000000 if x & 0x80000000 else x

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
        # `>>` em Python ja e aritmetico sobre negativos, entao o deslocamento
        # acontece no inteiro COM SINAL e o resultado volta mascarado.
        return (com_sinal(a) >> d) & M
    if sel == 0x6:
        return a | b
    if sel == 0x7:
        return a & b
    return 0


def exaustividade(casos):
    """A terceira pergunta. Ver o cabecalho."""
    falhas = []
    vistos = Counter(s for _, _, s in casos)

    faltando = [n for s, n in SEL_NOME.items() if vistos[s] == 0]
    if faltando:
        falhas.append(f"seletores validos AUSENTES do conjunto: {faltando}")

    invalidos = [s for s in vistos if s not in SEL_NOME]
    if not invalidos:
        falhas.append(
            "nenhum seletor INVALIDO no conjunto -- o ramo `default` das "
            "quatro implementacoes nao esta sendo exercitado, e uma delas "
            "poderia inferir latch sem que isso aparecesse"
        )

    # Os dois pares que PRECISAM discordar em algum caso.
    for nome_a, sa, nome_b, sb in (("SLT", 0x2, "SLTU", 0x3),
                                   ("SRL", 0x5, "SRA", 0xD)):
        discordam = any(
            alu_py(a, b, sa) != alu_py(a, b, sb)
            for a, b, s in casos if s in (sa, sb)
        )
        if not discordam:
            falhas.append(
                f"nenhum caso em que {nome_a} e {nome_b} dariam respostas "
                f"DIFERENTES -- uma implementacao que trocasse um pelo outro "
                f"passaria neste conjunto"
            )
    return falhas


def main():
    if len(sys.argv) < 4:
        sys.exit("uso: compara.py <casos> <esperado> nome=saida [nome=saida ...]")

    casos_cam, esperado_cam = sys.argv[1], sys.argv[2]
    casos = le_casos(casos_cam)
    esperado = le_saida(esperado_cam)

    print(f"casos: {len(casos)}")

    if len(casos) != len(esperado):
        sys.exit(f"ERRO: {len(casos)} casos mas {len(esperado)} linhas "
                 f"esperadas -- a referencia em C nao processou tudo")

    # A referencia em C contra a terceira opiniao em Python, ANTES de
    # comparar qualquer simulador. Se as duas discordarem, o problema esta na
    # referencia, e dizer "o Verilog esta errado" seria mentira.
    divergem = [
        (i, a, b, s, esperado[i], f"{alu_py(a, b, s):08x}")
        for i, (a, b, s) in enumerate(casos)
        if esperado[i] != f"{alu_py(a, b, s):08x}"
    ]
    if divergem:
        print(f"\nERRO: a referencia em C discorda da de Python em "
              f"{len(divergem)} casos. O problema e da REFERENCIA, nao dos "
              f"simuladores:")
        for i, a, b, s, c, py in divergem[:5]:
            nome = SEL_NOME.get(s, f"invalido(0x{s:x})")
            print(f"  linha {i+1}: {a:08x} {nome} {b:08x} -> C={c} Python={py}")
        return 1
    print("referencia em C == referencia em Python  (duas linguagens, mesmo resultado)")

    erro = 0
    for arg in sys.argv[3:]:
        if "=" not in arg:
            sys.exit(f"ERRO: esperava nome=arquivo, recebi {arg!r}")
        nome, caminho = arg.split("=", 1)
        try:
            saida = le_saida(caminho)
        except OSError as e:
            print(f"\n{nome:16s} ERRO ao ler {caminho}: {e}")
            erro = 1
            continue

        # A segunda pergunta, antes da primeira. Ver o cabecalho: `zip` daria
        # 10/10 num arquivo truncado.
        if len(saida) != len(esperado):
            print(f"\n{nome:16s} FALHOU: {len(saida)} linhas, esperadas "
                  f"{len(esperado)} -- saida truncada ou excedente")
            erro = 1
            continue

        ruins = [
            (i, casos[i], esperado[i], saida[i])
            for i in range(len(esperado)) if esperado[i] != saida[i]
        ]
        if ruins:
            print(f"\n{nome:16s} FALHOU: {len(ruins)} de {len(esperado)} casos")
            for i, (a, b, s), esp, got in ruins[:8]:
                n = SEL_NOME.get(s, f"invalido(0x{s:x})")
                print(f"  linha {i+1}: {a:08x} {n:>8s} {b:08x}"
                      f"  esperado={esp}  obtido={got}")
            erro = 1
        else:
            print(f"{nome:16s} OK   {len(saida)} de {len(saida)} identicos")

    # A terceira pergunta, por ultimo e sempre -- mesmo que tudo tenha batido.
    falhas = exaustividade(casos)
    if falhas:
        print("\nEXAUSTIVIDADE FALHOU -- o placar acima nao significa o que parece:")
        for f in falhas:
            print(f"  * {f}")
        erro = 1
    else:
        validos = len(SEL_NOME)
        print(f"\nexaustividade OK: {validos} seletores validos + invalidos "
              f"presentes; SLT/SLTU e SRL/SRA discordam em ao menos um caso")

    return erro


if __name__ == "__main__":
    sys.exit(main())
