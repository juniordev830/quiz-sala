# Histórico

## Não lançado

- Adiciona cobertura do banco por categoria, separando perguntas disponíveis, ativas e encerradas sem identificar perguntas.

- Adiciona resumo agregado de participação e acertos das rodadas encerradas, sem identificadores ou pontos.

- Protege a montagem do pacote fonte contra tamanho excessivo, alterações detectáveis e publicação parcial.

- Exporta totais agregados por pergunta das rodadas encerradas sem nomes, escolhas, categorias ou pontos.

- Rejeita separadores Unicode de linha e parágrafo internos nos rótulos da sala e do torneio, preservando a normalização externa e o estado em entradas inválidas.

- Consulta de totais por pergunta de rodada apurada, separando acertos, erros e respostas faltantes sem retornar escolhas, nomes ou pontos.

- Corrige a validação de listas impróprias de IDs ao iniciar rodadas, preservando o processo e o estado anterior.

- Adiciona fechamento condicional atômico quando todas as respostas da
  rodada conferida chegaram, sem alterar a opção de encerramento parcial.

- Limita também os bytes UTF-8 dos nomes e categorias do torneio; preserva
  nomes Unicode válidos e aplica ambos os limites após aparar espaços.

## 0.1.0

- Limita o diagnóstico interno do torneio a 1.024 eventos sem identidades,
  mantendo a sequência crescente e os relatórios de rodadas intactos.
- Recusa controles de terminal internos em equipes e categorias, preservando espaços externos válidos e Unicode comum.
- Recusa listas de opções que não sejam listas de palavras-chave Elixir.
- Neutraliza marcadores adicionais de fórmulas CSV após BOM e espaços.
- Inclui regressões e pacote fonte reproduzível, sem dependências de execução embarcadas.
