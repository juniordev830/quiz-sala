# Progresso da rodada sem revelar respostas

Quem conduz o quiz pode conferir quantas respostas ainda faltam antes de
fechar a rodada, sem ver as escolhas individuais nem antecipar o placar.

## Aceitação

- `QuizTournament.round_progress(pid)` retorna `{:ok, progresso}` para rodada
  aberta ou pausada. Inclui número, quantidade de perguntas, estado de pausa
  e equipes em ordem crescente de nome.
- Cada equipe aparece com o nome, a quantidade de respostas registradas e
  a quantidade restante. Equipes sem resposta aparecem com zero registros.
- Não inclui identificadores de perguntas, escolhas, gabaritos ou
  pontuação e não modifica o torneio.
- Sem rodada ativa, retorna `{:error, :no_active_round}`.

Verificação: `elixir tournament_test.exs` com equipes e perguntas fictícias.
