public interface AgentModelProvider {
    List<AgentEvent> runTurn(AgentTurn turn, AgentToolRegistry registry);
}