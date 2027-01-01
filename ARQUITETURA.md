# Arquitetura proposta — Quiz Sala

## Objetivo

Competição de perguntas por equipes em uma sala compartilhada.

## Escolha técnica

Salas concorrentes de perguntas com estado isolado, pontuação e respostas idempotentes.

Stack proposta: Elixir, Phoenix Channels e GenServer.

## Conceitos de domínio a detalhar

- Sala
- Equipe
- Pergunta
- Resposta

## Responsabilidades

| Camada | Responsabilidade |
| --- | --- |
| Entrada e interface | Receber dados, mostrar validações e apresentar o resultado |
| Casos de uso | Coordenar cada operação do escopo inicial |
| Domínio | Definir regras, invariantes e transformações sem depender da interface |
| Adaptadores | Isolar arquivos, persistência e serviços externos quando forem adicionados |

A estrutura de código será ajustada às convenções de Elixir; estas camadas descrevem responsabilidades e não impõem uma quantidade fixa de pastas.

## Entregas por etapas

1. Escrever um cenário de uso com entrada e resultado esperado.
2. Implementar a menor operação útil e tratar entrada inválida.
3. Concluir os demais itens do escopo inicial.
4. Adicionar persistência ou integração somente onde o fluxo precisar.
5. Registrar instalação, execução, validação e limitações.

## Escopo funcional

- [x] Criar sala e perguntas locais
- [x] Receber respostas das equipes pela API GenServer
- [x] Atualizar placar em memória conforme as regras
- [ ] Sala em rede com autorização e recuperação

## Dados e integrações

Não há serviços externos conectados nem dados reais neste pacote. Exemplos devem ser fictícios. Projetos que consultarem fontes públicas devem registrar a fonte, a data e as condições de uso junto dos dados importados.

## Estado de validação

Os módulos em Elixir já são executáveis localmente. As suítes ExUnit da sala e do torneio validam a API, incluindo concorrência e relatórios. A conferência do número da rodada e da quantidade de respostas é feita
no GenServer, no mesmo callback que apura a rodada, quando o organizador
exige completude; a API anterior preserva encerramentos parciais intencionais.
Phoenix Channels e armazenamento durável são propostas, não implementações atuais.

O resumo agregado do torneio calcula contagens sobre o histórico de rodadas encerradas dentro de um único callback GenServer. A inscrição fixa após a primeira abertura mantém consistente o denominador de oportunidades. A rodada aberta e os dados individuais não integram esse resultado.

A consulta local `question_bank_coverage/1` percorre o banco em uma chamada serializada do GenServer, usando o conjunto de questões já utilizadas e o conjunto da rodada ativa para distinguir as três situações sem alterar estado. O retorno inclui somente categorias e contagens; não é anonimização.
