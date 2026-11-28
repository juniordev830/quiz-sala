# Engenharia reversa e estudo — Quiz Sala

## Objetivo e fluxo

Quiz de perguntas por equipe com estado em Elixir. QuizRoom e QuizTournament usam processos GenServer para serializar ações. Leia os callbacks e os testes de inscrição, início de rodada e envio de resposta.

**Tecnologias identificadas** · Elixir.

**Revisão de referência** · `928941a0ff29`.

## Mapa do código

| Caminho | Papel de leitura | Símbolos selecionados |
| --- | --- | --- |
| [main.exs](../main.exs) | Ponto de leitura para entrada ou composição | `QuizRoom`, `start_link`, `answer`, `scoreboard`, `leaderboard`, `status`, `init`, `handle_call`, `QuizRoomTest` |
| [tournament.exs](../tournament.exs) | Implementação | `QuizTournament`, `start_link`, `register`, `unregister`, `add_question`, `start_round`, `submit`, `pause`, `resume` |
| [tournament_test.exs](../tournament_test.exs) | Implementação | `QuizTournamentTest`, `room`, `register`, `play` |

## Configuração e referências

Referências existentes: [ARQUITETURA.md](../ARQUITETURA.md), [docs/GUIA_DE_VALIDACAO.md](GUIA_DE_VALIDACAO.md).

## Roteiro de estudo e desenvolvimento

1. Comece pelo fluxo descrito acima e localize seus pontos de entrada no mapa. Acompanhe uma entrada válida até a transformação ou a resposta.
2. Abra um teste relacionado ao fluxo e descreva qual regra ele protege. Compare o tratamento esperado para entradas válidas, inválidas e nos limites.
3. Ao adicionar uma regra, determine qual módulo controla o dado e cubra o caso nesse nível. Em seguida, confira o efeito no comando, na API ou na interface de entrada.

**Pergunta de entrevista**

Por que operações da mesma rodada devem ser coordenadas pelo processo que detém o estado?

## Testes versionados

Os comandos e versões de runtime usados no CI ficam em [.github/workflows/ci.yml](../.github/workflows/ci.yml).

[Voltar ao README](../README.md).
