# Fechamento da rodada conferida

- `close_round(pid, numero_esperado)` apura somente se a rodada ativa ainda tiver o número inteiro positivo informado. A conferência é feita na mesma chamada serializada pelo GenServer que apura e fecha.
- Se outra rodada estiver ativa, devolve `{:error, :round_mismatch}` sem afetar respostas, placar ou histórico. Sem rodada ativa, devolve `{:error, :no_active_round}`. Número inválido devolve `{:error, :invalid_round_number}`.
- O resultado de sucesso e a possibilidade de fechar uma rodada pausada são os mesmos de `close_round(pid)`. A assinatura antiga mantém o comportamento sem conferência. Os números identificam rodadas somente naquela instância.
