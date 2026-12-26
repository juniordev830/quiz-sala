# Fechamento da rodada conferida

- `close_round(pid, numero_esperado)` apura somente se a rodada ativa ainda tiver o número inteiro positivo informado. A conferência é feita na mesma chamada serializada pelo GenServer que apura e fecha.
- Se outra rodada estiver ativa, devolve `{:error, :round_mismatch}` sem afetar respostas, placar ou histórico. Sem rodada ativa, devolve `{:error, :no_active_round}`. Número inválido devolve `{:error, :invalid_round_number}`.
- O resultado de sucesso e a possibilidade de fechar uma rodada pausada são os mesmos de `close_round(pid)`. A assinatura antiga mantém o comportamento sem conferência. Os números identificam rodadas somente naquela instância.

## Fechamento somente com todas as respostas

- `close_complete_round(pid, numero_esperado)` exige o mesmo número positivo
  de uma rodada ativa e também que o total de respostas válidas seja igual a
  equipes cadastradas × perguntas selecionadas.
- Caso faltem respostas, retorna `{:error, :round_incomplete}`. Nenhuma
  resposta, pausa, diagnóstico, pontuação ou histórico muda. Respostas
  incorretas já enviadas contam como concluídas. O resultado não divulga
  identidades, escolhas ou pontuação durante a rodada.
- A verificação e a apuração são feitas na mesma chamada GenServer, inclusive
  em uma rodada pausada. Chamadas simultâneas não apuram duas vezes.
- Os erros de número inválido, ausência e divergência de rodada são
  os mesmos do fechamento conferido. O fechamento intencional com respostas
  em branco continua possível pela API existente.
