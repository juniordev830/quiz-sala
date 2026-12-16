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

Conferir resposta duplicada, pontuação de equipe inexistente, pergunta malformada, reinício de sala e mensagens simultâneas ao processo.

## Próxima evolução

Ao evoluir para multiplayer, definir autorização de sala, persistência e recuperação de processo sem prometer que o GenServer sozinho fornece isso.

## Para submeter uma mudança

- [ ] Especificar problema e comportamento esperado.
- [ ] Anexar evidência de teste ou reprodução real.
- [ ] Revisar acessibilidade, privacidade e licenças quando aplicável.
- [ ] Submeter em branch separada e revisar antes de merge.
