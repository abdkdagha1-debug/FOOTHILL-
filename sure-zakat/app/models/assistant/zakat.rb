# Answers a chat opened from the Zakat page. Claude only words the answer:
# every rule comes from the approved knowledge pack, every personal figure
# from the same Zakat::Report the page shows, and the server checks and
# renders the result. An answer that fails the checks after one repair is
# replaced by a deterministic explanation built from the same facts.
class Assistant::Zakat < Assistant::Base
  def respond_to(message, assistant_message: nil)
    assistant_message ||= AssistantMessage.new(chat: chat, content: "", ai_model: message.ai_model)

    answer = Answerer.new(chat: chat, question: message.content, llm: llm).answer

    assistant_message.zakat_grounding = answer.grounding
    assistant_message.append_text!(answer.content)
    chat.update!(zakat_context: answer.context)
  rescue => e
    if assistant_message&.persisted?
      assistant_message.content.blank? ? assistant_message.destroy : assistant_message.update_columns(status: "failed")
    end
    chat.add_error(e)
  end

  private
    def llm
      Provider::Registry.get_provider(:anthropic) ||
        raise(Assistant::Error, "Anthropic access token is not configured (set ANTHROPIC_API_KEY)")
    end
end
