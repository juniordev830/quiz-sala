# Quiz Sala

**Navegação** · [Implementado na primeira versão](#implementado-na-primeira-versão) · [Como executar](#como-executar) · [Testes](#testes) · [Código e estudo](docs/ENGENHARIA_REVERSA.md)

Versão **0.1.0** — núcleo local de competição de perguntas por equipes.

## Implementado na primeira versão

A sala original remove espaços no início e no fim do nome da equipe antes de validar o limite de 80 bytes, registrar a resposta e exibir o placar.

**Elixir — núcleo executável de domínio.** Processo GenServer de sala de quiz, com placar serializado, validação de perguntas e uma resposta por equipe e pergunta. Inclui demonstração local e testes ExUnit.

## Como executar

Use **Elixir 1.18** e uma versão compatível do Erlang/OTP (a execução local
abaixo foi conferida com OTP 27). Na raiz do clone, confira a instalação e
rode a sala original. Não é necessário instalar dependências com Mix.

```sh
elixir --version
elixir main.exs --demo
```

A demonstração simula duas respostas fictícias e mostra um placar de 10
pontos para a Equipe Azul e 0 para a Equipe Verde. O comando termina após
exibir o placar: não inicia servidor nem mantém uma sala em funcionamento.
Para simular várias rodadas com pausa, apuração e exportação, siga o
[exemplo de torneio](#torneios-por-rodadas-nova-implementação).

## Mapa de arquitetura

<!-- mapa-arquitetura: referencia-2026-12-17 -->
```mermaid
flowchart TD
  subgraph painel["QUIZ SALA · DOIS MODOS LOCAIS"]
    direction TB
    demo("Demonstração local<br/>main.exs")
    sala("QuizRoom<br/>rótulos de linha única e respostas")
    roteiro("Testes do torneio<br/>tournament_test.exs")
    torneio("QuizTournament<br/>rótulos de linha única, rodadas e diagnóstico limitado")
    fechamento("Apuração atômica<br/>completude opcional")
    memoria("Estado em memória<br/>GenServer")
    consulta("Cobertura do banco por categoria, totais e CSV<br/>tournament.exs")
    pacote("Fontes permitidas → ZIP temporário validado → publicação exclusiva")
    demo -->|"simula respostas"| sala
    roteiro -->|"testa rodadas"| torneio
    sala -->|"mantém placar"| memoria
    torneio -->|"mantém estado"| memoria
    torneio -->|"confere rodada e respostas"| fechamento
    fechamento -->|"atualiza placar e histórico"| memoria
    torneio -->|"resume ou exporta"| consulta
    roteiro -->|"incluído no pacote"| pacote
  end
  style painel fill:#e4e8fb,stroke:#9b8cba,color:#232642
  classDef card fill:#f1f3ff,stroke:#8b80ad,color:#222440,stroke-width:1.4px
  class demo,sala,roteiro,torneio,fechamento,memoria,consulta,pacote card
  linkStyle default stroke:#51466e,stroke-width:2px
```

A [sala original](main.exs) e o [torneio por rodadas](tournament.exs) são dois módulos independentes. Cada execução hospeda seu próprio estado em memória por processo GenServer. Não compartilham placar e não iniciam servidor de rede. O [teste do torneio](tournament_test.exs) percorre as operações e as exportações.

## Testes

Rode as duas suítes, também a partir da raiz:

```sh
elixir main.exs --self-test
elixir tournament_test.exs
```

A primeira verifica o núcleo da sala; a segunda verifica torneios, relatórios
e concorrência. As duas devem terminar com `0 failures`. O workflow
`.github/workflows/ci.yml` executa ambas no GitHub Actions; consulte a aba
Actions para ver o resultado associado ao commit.

## Organização e limites

Código e exemplos: `main.exs`. Os dados de exemplo são fictícios. As funções de domínio são separadas da leitura de argumentos no mesmo arquivo para manter a primeira versão pequena e revisável.

A sala existe em memória e se encerra com o processo. A demonstração usa perguntas fictícias. Não há interface de sala, rede, autenticação, temporizador ou Phoenix Channels ainda.

A proposta completa de evolução está em `ARQUITETURA.md`. As tecnologias propostas nessa arquitetura não devem ser interpretadas como dependências já implementadas.

## Próximas entregas

A criação da sala, o cadastro de perguntas e o registro de respostas já
funcionam em memória. No torneio, o placar só muda ao apurar uma rodada fechada.
O próximo passo para uso multiplayer seria disponibilizar a sala em rede,
com controle de acesso e recuperação do estado.

Licença: ainda não definida.

## Documentação de desenvolvimento

O [guia de validação e evolução](docs/GUIA_DE_VALIDACAO.md) registra o estado atual, os testes e os próximos incrementos deste projeto.

## Incremento: ranking e status de sala

A sala GenServer agora disponibiliza `QuizRoom.leaderboard(pid, limite)` com ordenação determinística (maior pontuação primeiro; desempate por nome) e `QuizRoom.status(pid)` com total de perguntas, equipes e respostas recebidas. Equipes com nome em branco são rejeitadas.

```bash
elixir main.exs --self-test
```

A implementação continua local, em memória e sem comunicação em rede.

## Torneios por rodadas (nova implementação)

O módulo `tournament.exs` complementa o GenServer original sem alterar sua API.
Ele permite cadastrar até 500 perguntas, configurar até 500 equipes, iniciar rodadas
com perguntas não repetidas, receber respostas concorrentes, pausar/retomar a
rodada, fechar e apurar os resultados (inclusive exigindo todas as respostas). O placar só é atualizado ao fechar a rodada,
evitando divulgar respostas corretas durante a competição. A seleção de perguntas exige uma lista própria (terminada em `[]`) não vazia de IDs inteiros. Se a sala estiver pronta para iniciar uma rodada, entradas malformadas, inclusive listas impróprias como `[1 | 2]`, retornam `{:error, :invalid_round}` sem encerrar a sala ou alterar o estado.

```sh
elixir -r tournament.exs -e '
{:ok, pid} = QuizTournament.start_link(%{
  1 => %{correct: 2, points: 10, category: "História"},
  2 => %{correct: 4, points: 20, category: "Ciências"}
})
{:ok, "Azul"} = QuizTournament.register(pid, "Azul")
{:ok, "Verde"} = QuizTournament.register(pid, "Verde")
{:ok, 1} = QuizTournament.start_round(pid, [1, 2])
{:ok, :recorded} = QuizTournament.submit(pid, "Azul", 1, 2)
{:ok, _} = QuizTournament.close_round(pid)
{:ok, rodada} = QuizTournament.round_report(pid, 1)
IO.puts("Respostas na rodada: #{rodada.submissions}")
IO.inspect(QuizTournament.leaderboard(pid))
IO.puts(QuizTournament.export_csv(pid))
'
```

A consulta da rodada imprime `Respostas na rodada: 1`.
`round_report(pid, numero)` retorna apenas a rodada apurada, sem consultar todas
as rodadas nem expor respostas da rodada ativa (`:round_not_closed`).

Confira o placar: Azul termina em primeiro com 10 pontos; Verde termina
em segundo com 0 pontos. O CSV tem duas linhas de dados, abaixo do cabeçalho:
`Azul,10,1,0,1,1,1` e `Verde,0,0,0,0,0,1`. Nenhum erro foi contado
para Verde: perguntas em branco não são respostas incorretas.

Para organizar a próxima rodada, `QuizTournament.remaining_question_ids(pid)`
lista em ordem crescente os IDs ainda disponíveis. Perguntas já selecionadas
saem da lista assim que a rodada começa, mesmo se ela for pausada. A consulta
não modifica o torneio nem retorna gabaritos. `QuizTournament.question_ids(pid)`
continua mostrando todo o banco.

Use `QuizTournament.remaining_question_ids(pid, "História")` para obter só
os IDs ainda não utilizados de uma categoria exata, na ordem numérica,
sem acessar o gabarito. A categoria aceita espaços nas pontas e distingue
maiúsculas e acentos. O retorno é `{:ok, ids}`, inclusive se a lista estiver
vazia, ou `{:error, :invalid_category}` para um nome inválido.

Para acompanhar a rodada aberta ou pausada, use
`QuizTournament.round_progress(pid)`. O retorno informa a quantidade de
perguntas e, por equipe, quantas respostas foram registradas e quantas faltam.
A consulta não mostra escolhas, gabaritos ou pontos. Sem rodada ativa,
retorna `{:error, :no_active_round}`. Veja os [critérios](docs/SPEC-PROGRESSO-DA-RODADA.md).

Para projetar apenas o progresso geral, use `QuizTournament.round_totals(pid)`.
O retorno traz número e estado de pausa da rodada, quantidades de perguntas
e equipes e totais de respostas enviadas e restantes, sem nomes, escolhas
ou pontos. Funciona também durante a pausa. Sem rodada aberta, retorna
`{:error, :no_active_round}`.

Para identificar quais perguntas ainda aguardam respostas, use
`QuizTournament.round_question_totals(pid)`. O retorno lista as perguntas na
ordem da rodada, com o ID e as contagens de respostas enviadas e faltantes;
não inclui nomes, escolhas nem pontuação. A consulta funciona durante a
pausa e retorna `{:error, :no_active_round}` fora de uma rodada.

Para projetar o resultado de uma rodada **já apurada** sem nomes, escolhas,
gabaritos, IDs de perguntas ou pontuação por equipe, use
`QuizTournament.closed_round_totals(pid, numero)`. O retorno `{:ok, mapa}`
contém `number`, `question_count`, `team_count`, `submitted`, `correct`,
`wrong` e `remaining` (perguntas não respondidas, não erros). Uma rodada
aberta/pausada retorna `{:error, :round_not_closed}`, uma inexistente
`{:error, :unknown_round}` e número inválido `{:error, :invalid_round}`.
A consulta não altera a competição; totais de grupos pequenos ainda podem
permitir inferências, portanto não garantem anonimato.

Para planejar as próximas rodadas, consulte
`QuizTournament.question_bank_coverage(pid)`. A lista ordenada por categoria
mostra `total`, `available` (ainda não selecionadas), `active` (rodada
aberta ou pausada) e `closed` (já encerradas). Cada pergunta pertence a
uma única situação, e os totais reconciliam. A consulta não altera o banco
nem expõe IDs, alternativas, gabaritos, nomes ou pontuações. A categoria
é exibida como cadastrada após normalização externa; em grupos pequenos,
os totais podem permitir inferências. Não representa uma seleção automática
de perguntas.

Para acompanhar a participação acumulada em todas as rodadas **encerradas**,
use `QuizTournament.tournament_totals(pid)`. Retorna um mapa com `rounds`,
`questions`, `possible`, `submitted`, `correct`, `wrong` e `remaining`.
`possible` é o total de perguntas usadas multiplicado pelas equipes inscritas
(inscrição bloqueada após a primeira abertura); `remaining` conta lacunas de
rodadas encerradas, não respostas pendentes da rodada aberta. Antes do primeiro
encerramento, todos os valores são zero. Não retorna nomes, escolhas, IDs,
categorias ou pontos; não modifica a competição. Contagens podem permitir
inferências em grupos pequenos e não constituem anonimização.

Para revisar quais perguntas de uma rodada já apurada concentraram erros ou
ficaram sem resposta, use `QuizTournament.closed_round_question_totals(pid, numero)`.
O mapa contém `number`, `team_count` e `questions`, na ordem da rodada; cada
linha tem `id`, `submitted`, `correct`, `wrong` e `remaining`. Não retorna
nomes, escolhas, gabaritos nem pontos individuais. As perguntas não respondidas
não contam como erros. Os erros de número inválido, rodada aberta/pausada ou
inexistente são os mesmos de `closed_round_totals/2`. O relatório não altera
o estado; grupos pequenos ainda permitem inferências e não garantem anonimato.

Para exportar apenas a participação e os acertos por pergunta das rodadas
encerradas, use `QuizTournament.export_question_totals_csv(pid)`. O CSV
contém `round,question,submitted,correct,wrong,remaining`, em ordem de
rodada e na ordem original das perguntas. Rodadas abertas ou pausadas não
aparecem; antes do primeiro encerramento, retorna somente o cabeçalho.
Não inclui nomes, escolhas, categorias ou pontos. Em grupos pequenos, os
totais podem permitir inferências; avalie o público antes de compartilhar.


Para fechar a rodada que você conferiu, passe seu número:
`QuizTournament.close_round(pid, numero_esperado)`. Se o pedido chegar
depois que outra rodada começou, retorna `{:error, :round_mismatch}` sem
fechar nem apurar a rodada atual. A função antiga sem o número permanece
disponível. Veja os [critérios](docs/SPEC-FECHAMENTO-CONDICIONAL.md).

Para evitar apurar uma rodada antes de todas as equipes responderem todas as
perguntas, use `QuizTournament.close_complete_round(pid, numero_esperado)`.
A conferência da rodada e do total de respostas acontece na mesma chamada
serializada que fecha a rodada. Se ainda faltarem respostas, retorna
`{:error, :round_incomplete}`, sem alterar o estado, placar ou histórico;
consulte `round_totals(pid)` para obter as quantidades sem nomes ou escolhas.
Todos os envios válidos contam, inclusive respostas incorretas. Uma rodada
pausada e completa também pode ser apurada. Os erros de número, rodada
inexistente e divergente são os mesmos do fechamento conferido.
Use `close_round(pid, numero_esperado)` quando decidir encerrar
intencionalmente com respostas em branco.

Para pausar ou retomar a rodada que você conferiu, use
`QuizTournament.pause(pid, numero_esperado)` ou
`QuizTournament.resume(pid, numero_esperado)`. Ambas recusam um número
inválido, a ausência de rodada ativa ou uma rodada diferente, sem alterar o
torneio. As funções antigas sem número continuam disponíveis.

O torneio mantém internamente somente os últimos 1.024 eventos de diagnóstico,
com sequência crescente e tipo de operação, sem nomes de equipes, IDs de
perguntas ou escolhas. Essa janela não é um log de auditoria nem altera os
relatórios de rodadas encerradas. O restante do estado é volátil e deve ser
protegido de processos não confiáveis.

As pontuações usam o valor da pergunta e bônus de sequência de até 6 pontos
por resposta correta. Erros zeram a sequência; questões não respondidas não
são contabilizadas como erros. O relatório por categoria e o histórico de rodadas
permitem acompanhar o desempenho de cada equipe.

Para baixar o relatório de respostas de uma só rodada encerrada, use
`QuizTournament.export_answers_csv(pid, numero_da_rodada)`. A função retorna
`{:ok, csv}` com o mesmo cabeçalho, escape e formato do relatório geral, mantendo
em branco a escolha onde não houve resposta. Rodadas abertas, pausadas ou
inexistentes retornam `{:error, :round_not_closed}`; números que não sejam
inteiros positivos retornam `{:error, :invalid_round_number}`. As outras rodadas
não são incluídas e o torneio não muda. Para baixar todo o histórico encerrado,
use `QuizTournament.export_answers_csv(pid)`, como antes.

### Testes e CI

```sh
elixir main.exs --self-test
elixir tournament_test.exs
```

O workflow executa **ambas** as suítes em Elixir 1.18. A suíte adicional cobre
validação, limites, concorrência, segurança da exportação CSV, pontuação,
placar, histórico e isolamento entre salas. CSV neutraliza marcadores de fórmulas também após espaços, BOM e variantes
de largura inteira. Isso reduz o risco, mas não garante o comportamento de
todos os importadores; dados não confiáveis devem ser importados como texto.
Nomes e categorias rejeitam controles Unicode C0/C1 e separadores de
linha (U+2028) ou parágrafo (U+2029) internos após a normalização.
Isso mantém os rótulos em uma linha; o emoji e outros caracteres visíveis
continuam aceitos, assim como espaços externos removidos pelo trim. No torneio, nomes de equipe têm até 80 grafemas e 320 bytes
UTF-8; categorias, até 60 grafemas e 240 bytes, após remover espaços
externos. Esses limites simultâneos evitam que sequências de marcas
combinantes ocupem memória sem respeitar o limite aparente de texto.
Opções devem ser listas de palavras-chave Elixir.

### Limites atuais

O estado permanece em memória: reiniciar o processo encerra a competição.
Não há autenticação, cronômetro persistente, banco de dados ou comunicação
via WebSocket. Esses itens exigem implementação própria e não são anunciados
como recursos já entregues.

## Código e roteiro de estudo

Por que operações da mesma rodada devem ser coordenadas pelo processo que detém o estado? O [guia de engenharia reversa](docs/ENGENHARIA_REVERSA.md) reúne o mapa dos módulos e uma pergunta técnica baseada no projeto.

Mantido por [João Junior](https://github.com/juniordev830).


## Pacote fonte local e reproduzibilidade

Com Elixir 1.18, Erlang/OTP 27 e Python 3:

```sh
python3 tools/package_source.py
python3 tools/verify_source.py
elixir tools/benchmark.exs
```

O ZIP versionado inclui somente fontes, testes e documentação de uma lista
explícita; não inclui Erlang/Elixir, dados de participantes ou executáveis.
O verificador gera duas cópias idênticas, extrai em diretório temporário e
executa as duas suítes e a demonstração. A montagem limita cada fonte a
2.000.000 bytes, confere as identidades antes da montagem e publicação e
valida a lista/CRC do ZIP temporário; só então cria o destino exclusivo, sem
sobrescrever. Requer Linux/POSIX, checkout estável e confiável e filesystem
com hardlinks; a conferência não é um snapshot atômico. Para validar apenas
o pacote sem Elixir, execute `python3 tools/verify_source.py --package-only`.
Essa opção não executa as suítes Elixir. O CI usa a mesma imagem Elixir
pinada, sem rede na execução extraída. Reversão: execute o commit anterior
em outro checkout; nenhum estado persistente é migrado. Consulte o
[histórico](CHANGELOG.md) e o [benchmark](docs/GUIA_DE_VALIDACAO.md).
Ainda não há licença autoral declarada: não redistribua comercialmente.
