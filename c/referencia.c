/* referencia.c — a ALU do RV32I em C, e a geradora dos casos.
 *
 *     gcc -O2 -o build/referencia c/referencia.c
 *     ./build/referencia --gera 20000 > dados/casos.txt
 *     ./build/referencia --roda dados/casos.txt > build/esperado.txt
 *
 * ## Por que C é a referência
 *
 * Porque a ALU é inteira, e C expõe exatamente as operações que o RV32I
 * define — com as mesmas armadilhas de sinal, no mesmo lugar. Uma referência
 * em Python esconderia duas delas:
 *
 *   * `>>` em Python é sempre aritmético (inteiros têm sinal e precisão
 *     arbitrária), então `SRL` precisaria ser emulado com máscara;
 *   * `<` em Python compara inteiros matemáticos, então `SLTU` precisaria de
 *     conversão explícita.
 *
 * Em C as duas saem de declarar o tipo certo — que é a mesma decisão que
 * Verilog e VHDL exigem. A referência erra pelos mesmos motivos que as
 * implementações erram, e isso é o que a torna uma referência útil.
 *
 * ## Os tres campos saem com OITO digitos, inclusive o seletor
 *
 * O seletor cabe em um digito hexadecimal, e a primeira versao o imprimia
 * assim. O Verilog aceitou: o `%h` do `$fscanf` le quantos digitos houver, e
 * os 4200 casos bateram com esta referencia na primeira execucao.
 *
 * **O VHDL recusou.** O `hread` do `std.textio` exige que o numero de digitos
 * CASE com a largura do vetor de destino -- um digito para um vetor de 32
 * bits faz a leitura falhar, o testbench pulou TODAS as 4200 linhas, e a
 * simulacao terminou com "nenhum caso lido de dados/casos.txt".
 *
 * O sintoma nao menciona largura: ele diz que o arquivo nao tinha casos,
 * quando o arquivo tinha 84 KB e o Verilog acabara de ler os 4200. Isso faz a
 * causa parecer do VHDL -- quando e do FORMATO, que era ambiguo, e que so uma
 * das duas linguagens tinha o rigor de recusar.
 *
 * Oito digitos em todos os campos tira a ambiguidade, e e o formato que as
 * tres linguagens leem igual.
 *
 * ## E os dois comportamentos indefinidos que este arquivo evita
 *
 * **1. Deslocar por 32 ou mais é indefinido em C.** `x << 32` com `x` de 32
 * bits não é zero: é UB, e o compilador pode emitir qualquer coisa — em x86 a
 * instrução de hardware mascara por 31 e devolve `x`, em ARM devolve zero.
 *
 * O RV32I manda usar `b[4:0]`, então a máscara é obrigatória de qualquer
 * forma. Ela está aqui como `& 31`, e é a mesma máscara que o Verilog faz com
 * `b[4:0]`.
 *
 * **2. Deslocar um negativo à direita é definido pela implementação.**
 * `(-8) >> 1` em C é "implementation-defined" até o C++20; o GCC faz
 * deslocamento aritmético, mas depender disso seria depender do compilador.
 *
 * Este arquivo usa `int32_t` e documenta a dependência. A alternativa
 * portátil — construir a máscara de sinal à mão — tornaria a referência MENOS
 * parecida com o que o hardware faz, e o objetivo é que ela seja o espelho.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
    SEL_ADD  = 0x0,
    SEL_SUB  = 0x8,
    SEL_SLL  = 0x1,
    SEL_SLT  = 0x2,
    SEL_SLTU = 0x3,
    SEL_XOR  = 0x4,
    SEL_SRL  = 0x5,
    SEL_SRA  = 0xD,
    SEL_OR   = 0x6,
    SEL_AND  = 0x7
};

static uint32_t alu(uint32_t a, uint32_t b, uint32_t sel)
{
    /* A máscara de cinco bits, igual ao `b[4:0]` do Verilog. Ver o cabeçalho:
     * sem ela, deslocar por 32 é comportamento indefinido em C. */
    const unsigned d = (unsigned)(b & 31u);

    switch (sel) {
    case SEL_ADD:  return a + b;   /* transbordo descartado, como o RV32I manda */
    case SEL_SUB:  return a - b;
    case SEL_SLL:  return a << d;

    /* `SLT` compara COM SINAL: o cast para int32_t é o `$signed()` do
     * Verilog e o `signed()` do VHDL. */
    case SEL_SLT:  return ((int32_t)a < (int32_t)b) ? 1u : 0u;

    /* `SLTU` compara SEM SINAL: nenhum cast, porque `uint32_t` já é o tipo. */
    case SEL_SLTU: return (a < b) ? 1u : 0u;

    case SEL_XOR:  return a ^ b;

    /* `SRL`: lógico. `a` é `uint32_t`, então `>>` enche com zero. */
    case SEL_SRL:  return a >> d;

    /* `SRA`: aritmético. O cast para `int32_t` é o que replica o bit de
     * sinal -- e é a mesma decisão que o `$signed(a) >>> d` do Verilog. */
    case SEL_SRA:  return (uint32_t)((int32_t)a >> d);

    case SEL_OR:   return a | b;
    case SEL_AND:  return a & b;

    /* O mesmo `default` do Verilog: zero. Lá ele evita inferir latch; aqui
     * ele só espelha a decisão, para que seletores inválidos sejam
     * comparáveis. */
    default:       return 0u;
    }
}

/* Um gerador congruente linear, escrito à mão.
 *
 * `rand()` da libc varia entre plataformas, e os casos TÊM de ser os mesmos
 * em toda máquina -- senão duas execuções comparariam conjuntos diferentes, e
 * uma divergência não se reproduziria.
 *
 * Os parâmetros são os do `MMIX` de Knuth, e a escolha é irrelevante para o
 * propósito: o que importa é ser determinístico e estar escrito aqui. */
static uint64_t estado = 20261202u;

static uint32_t proximo(void)
{
    estado = estado * 6364136223846793005ULL + 1442695040888963407ULL;
    return (uint32_t)(estado >> 32);
}

/* Os valores que mais revelam erro, misturados aos aleatórios.
 *
 * Um conjunto só aleatório quase nunca gera `0x80000000` ou `0xFFFFFFFF`, e
 * são exatamente eles que separam `SLT` de `SLTU` e `SRL` de `SRA`. */
static const uint32_t INTERESSANTES[] = {
    0x00000000u, 0x00000001u, 0x7FFFFFFFu, 0x80000000u,
    0xFFFFFFFFu, 0xFFFFFFFEu, 0x0000001Fu, 0x00000020u,
    0x55555555u, 0xAAAAAAAAu
};
#define N_INTERESSANTES (sizeof INTERESSANTES / sizeof INTERESSANTES[0])

static uint32_t valor(void)
{
    uint32_t r = proximo();
    /* Um terço dos valores vem da lista. */
    if ((r % 3u) == 0u)
        return INTERESSANTES[proximo() % N_INTERESSANTES];
    return proximo();
}

static const uint32_t SELETORES[] = {
    SEL_ADD, SEL_SUB, SEL_SLL, SEL_SLT, SEL_SLTU,
    SEL_XOR, SEL_SRL, SEL_SRA, SEL_OR, SEL_AND,
    /* Dois seletores INVÁLIDOS, de propósito: eles fixam o `default` das
     * quatro implementações. Sem eles, uma implementação que inferisse latch
     * passaria. */
    0x9u, 0xFu
};
#define N_SELETORES (sizeof SELETORES / sizeof SELETORES[0])

static int gera(long n)
{
    /* O par exaustivo primeiro: cada seletor contra cada combinação da lista
     * de interessantes. São 12 x 10 x 10 = 1200 casos que NÃO dependem do
     * gerador, e que cobrem todos os limites de sinal. */
    for (size_t s = 0; s < N_SELETORES; s++)
        for (size_t i = 0; i < N_INTERESSANTES; i++)
            for (size_t j = 0; j < N_INTERESSANTES; j++)
                printf("%08" PRIx32 " %08" PRIx32 " %08x\n",
                       INTERESSANTES[i], INTERESSANTES[j],
                       (unsigned)SELETORES[s]);

    for (long k = 0; k < n; k++) {
        uint32_t a = valor();
        uint32_t b = valor();
        uint32_t s = SELETORES[proximo() % N_SELETORES];
        printf("%08" PRIx32 " %08" PRIx32 " %08x\n", a, b, (unsigned)s);
    }
    return 0;
}

static int roda(const char *caminho)
{
    FILE *fh = fopen(caminho, "r");
    if (!fh) {
        fprintf(stderr, "erro: nao consegui abrir %s\n", caminho);
        return 66;
    }
    uint32_t a, b, s;
    long n = 0;
    while (fscanf(fh, "%" SCNx32 " %" SCNx32 " %" SCNx32, &a, &b, &s) == 3) {
        printf("%08" PRIx32 "\n", alu(a, b, s));
        n++;
    }
    fclose(fh);
    if (n == 0) {
        fprintf(stderr, "erro: nenhum caso lido de %s\n", caminho);
        return 65;
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--gera") == 0)
        return gera(strtol(argv[2], NULL, 10));
    if (argc == 3 && strcmp(argv[1], "--roda") == 0)
        return roda(argv[2]);

    fprintf(stderr, "uso: referencia --gera <n> | --roda <casos.txt>\n");
    return 64;
}
