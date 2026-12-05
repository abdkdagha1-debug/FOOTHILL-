# One Messages API request whose result comes back through a single tool, for
# features that build their own prompt and validate the result themselves.
class Provider::Anthropic::StructuredRequester
  include Provider::Anthropic::Concerns::UsageRecorder
  include Provider::Anthropic::Concerns::StructuredOutput

  attr_reader :client, :model, :family

  def initialize(client, model:, family: nil)
    @client = client
    @model = model
    @family = family
  end

  def request(system:, messages:, tool:, operation:, max_tokens:, timeout:)
    tool_name = tool.fetch(:name)
    response = create_structured_message(
      tool_name: tool_name,
      operation: operation,
      model: model,
      max_tokens: max_tokens,
      system_: Provider::Anthropic.structured_output_system(system, model, tool_name),
      messages: messages,
      tools: [ tool ],
      tool_choice: Provider::Anthropic.structured_output_tool_choice(model, tool_name),
      request_options: { timeout: timeout, max_retries: 1 }
    )
    record_usage(model, response.usage, operation: operation)

    tool_use = Array(response.content).find { |block| structured_block_type(block) == :tool_use }
    raise Provider::Anthropic::Error, "Model did not invoke #{tool_name} (stop_reason: #{response.stop_reason})" unless tool_use

    input = structured_block_input(tool_use)
    input = JSON.parse(input) if input.is_a?(String)
    input.is_a?(Hash) ? input.deep_stringify_keys : {}
  rescue => e
    record_usage_error(model, operation: operation, error: e)
    raise
  end
end
