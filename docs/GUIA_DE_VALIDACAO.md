# Quiz Sala: guia técnico

## Escopo real

Demonstração local em Elixir com uma sala GenServer e um torneio por rodadas. Não há servidor multiplayer nem persistência.

## Arquivos relacionados

`main.exs` contém a sala original, `tournament.exs` contém o torneio e `ARQUITETURA.md` descreve a evolução planejada.

## Procedimento de validação

Com Elixir 1.18 e Erlang/OTP compatível, rode na raiz do repositório:

```sh
elixir main.exs --demo
elixir main.exs --self-test
elixir tournament_test.exs
```

As duas suítes devem terminar com `0 failures`. Para verificar o fluxo de
cadastro, resposta, apuração e exportação, execute também o
[exemplo do torneio](../README.md#torneios-por-rodadas-nova-implementação).

Se algo não puder ser executado, registrar como pendente, sem afirmar sucesso. Preservar resultados reais de CI vinculados aos commits relevantes.

## Casos para revisão

Conferir resposta duplicada, pontuação de equipe inexistente, pergunta malformada, reinício de sala e mensagens simultâneas ao processo. Verificar fechamento completo com respostas faltantes, rodada divergente e número inválido, inclusive em pausa; conferir que dois pedidos concorrentes não apuram a mesma rodada duas vezes e que o fechamento parcial explícito permanece disponível.

## Próxima evolução

Ao evoluir para multiplayer, definir autorização de sala, persistência e recuperação de processo sem prometer que o GenServer sozinho fornece isso.

## Para submeter uma mudança

- [ ] Especificar problema e comportamento esperado.
- [ ] Anexar evidência de teste ou reprodução real.
- [ ] Revisar acessibilidade, privacidade e licenças quando aplicável.
- [ ] Submeter em branch separada e revisar antes de merge.


## Medição local de referência — 25/12/2026

Elixir 1.18.3, OTP 27, Linux, dois schedulers, dados fictícios, um processo
GenServer por medição e chamadas sequenciais. Uma rodada de aquecimento e
mediana de três medições; criação e registro de equipes fora dos tempos.
Comando: `elixir tools/benchmark.exs`.

| Respostas (equipes × perguntas) | Registro (ms) | Apuração (ms) | CSV (ms) |
|---:|---:|---:|---:|
| 100 (10 × 10) | 0,405 | 0,035 | 1,330 |
| 625 (25 × 25) | 2,817 | 0,205 | 7,678 |
| 2.500 (50 × 50) | 15,187 | 1,018 | 31,668 |

Não representa vazão de produção nem carga máxima. Os números acima são
referência anterior à limitação dos eventos. O diagnóstico interno agora mantém
uma fila de até 1.024 eventos contendo apenas tipo e sequência, com inserção e
remoção de custo amortizado constante. A regressão registra e remove uma equipe
fictícia 600 vezes, verifica a janela e a ausência de identidade, e confirma
que outra rodada pode ser apurada normalmente. O histórico de rodadas encerradas
e os resultados não são alterados. Antes de expor o jogo em rede, medir carga
concorrente e integrar autenticação e recuperação. A versão local não garante
sigilo frente a outro processo com acesso ao mesmo runtime.

A suíte do torneio verifica que uma seleção malformada de perguntas (inclusive listas impróprias de Elixir) retorna erro sem derrubar o GenServer nem perder registros ou rodadas anteriores.

## Empacotamento independente

Execute `python3 tools/verify_source.py --package-only` para testar falha
de escrita, limites exato/acima, alteração durante montagem, destino
existente e links simbólicos, tanto na origem quanto no pacote extraído.
Confere também três reconstruções idênticas. A opção não valida o runtime Elixir;
a execução completa sem essa opção continua obrigatória no CI.
