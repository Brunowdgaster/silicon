#!/usr/bin/env python3
"""gera_mutantes.py — gera os mutantes de asm/alu.S, em build/.

## As duas naturezas de mutante aqui

**Negativas** (`m1`, `m2`): trocam uma instrução por sua vizinha de sinal, e
a saída TEM de divergir. São as armadilhas que a ALU existe para pegar.

**Positiva** (`m4`): acrescenta a máscara de 5 bits à mão, e a saída NÃO pode
mudar — porque `sll`/`srl`/`sra` usam `rs2[4:0]` por definição da codificação.
É assim que a afirmação "a máscara está no silício, não no meu código" deixa
de ser leitura da especificação e passa a ser medição.

## O mutante que foi RETIRADO, e por quê

Havia um `m3` que trocava `srl` por `sra` dentro de `escreve_hex8`. Ele
produzia saída idêntica nos 4200 casos — não por falta de dados, mas porque o
`andi t0, t0, 0xF` seguinte descarta exatamente os bits em que as duas
instruções diferem.

Era uma mutação **incapaz de mutar**, e um verde que não pode ficar vermelho
não é informação. Ele também revelou que um comentário meu no `alu.S` estava
errado, e esse comentário foi corrigido em vez de apagado.
"""

import io
import os
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

MUTANTES = [
    ("m1_srl_vira_sra",  "op_srl:  srl  a2, a0, a1",
                         "op_srl:  sra  a2, a0, a1", "diverge"),
    ("m2_slt_vira_sltu", "op_slt:  slt  a2, a0, a1",
                         "op_slt:  sltu a2, a0, a1", "diverge"),
    ("m4_mascara_a_mao", "op_sll:  sll  a2, a0, a1",
                         "op_sll:  andi a1, a1, 31\n         sll  a2, a0, a1",
                         "identico"),
]


def main():
    alvo = os.path.join(RAIZ, "asm", "alu.S")
    s = io.open(alvo, encoding="utf-8").read()
    saida = os.path.join(RAIZ, "build")
    os.makedirs(saida, exist_ok=True)

    for nome, velho, novo, _ in MUTANTES:
        n = s.count(velho)
        if n != 1:
            print("o mutante %s casou %d vezes, e nao 1.\n"
                  "Uma mutacao que nao muta devolve verde sem informacao, "
                  "entao isto e falha e nao aviso." % (nome, n), file=sys.stderr)
            return 1
        io.open(os.path.join(saida, nome + ".S"), "w",
                encoding="utf-8", newline="\n").write(s.replace(velho, novo, 1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
