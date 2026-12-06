package pe.edu.utp.ebenezer.service.ai.tool;

import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Component;

import lombok.RequiredArgsConstructor;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantAction;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantActionTarget;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantBlock;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantBlockItem;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantBlockType;
import pe.edu.utp.ebenezer.api.dto.ai.AssistantTone;
import pe.edu.utp.ebenezer.api.dto.sale.SaleHistoryResponse;
import pe.edu.utp.ebenezer.domain.enums.SaleHistoryAction;
import pe.edu.utp.ebenezer.service.ai.tool.ToolArguments.DateRange;
import pe.edu.utp.ebenezer.service.sale.SaleService;
import tools.jackson.databind.JsonNode;

@Component
@RequiredArgsConstructor
public class SaleCancellationsTool implements AssistantTool {

    private static final int MAX_ROWS = 15;
    private static final DateTimeFormatter DATE_TIME = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm");

    private final SaleService saleService;

    @Override
    public String name() {
        return "get_sale_cancellations";
    }

    @Override
    public String description() {
        return "Consulta el historial de ventas anuladas (llamadas eliminadas en la pantalla). "
                + "Úsala para saber si alguien eliminó o anuló una venta, cuántas, quién, cuándo y por qué. "
                + "El período se refiere a la fecha de anulación. Para un día específico, usa esa fecha en from y to.";
    }

    @Override
    public Map<String, Object> parameters() {
        return ToolSchemas.object(ToolSchemas.dateRangeProperties("Por defecto hoy"), List.of());
    }

    @Override
    public AssistantToolResult execute(JsonNode arguments) {
        LocalDate today = LocalDate.now();
        DateRange range = ToolArguments.dateRange(arguments, today, today);
        List<SaleHistoryResponse> cancellations = saleService.findChanges(range.from(), range.to()).stream()
                .filter(change -> change.action() == SaleHistoryAction.CANCELLED)
                .toList();
        List<SaleHistoryResponse> recent = cancellations.stream().limit(MAX_ROWS).toList();
        var data = Map.of(
                "from", range.from().toString(),
                "to", range.to().toString(),
                "cancellationCount", cancellations.size(),
                "detailsTruncated", recent.size() < cancellations.size(),
                "cancellations", recent.stream().map(change -> Map.of(
                        "cancelledBy", change.userName(),
                        "cancelledAt", change.createdAt().format(DATE_TIME),
                        "reason", reason(change))).toList());

        List<AssistantBlock> blocks = recent.isEmpty() ? List.of() : List.of(new AssistantBlock(
                AssistantBlockType.LIST, "Ventas anuladas", recent.stream().map(change -> new AssistantBlockItem(
                        "Venta #" + change.saleId() + " · " + change.userName(),
                        change.createdAt().format(DATE_TIME) + " · " + reason(change),
                        "Anulada", AssistantTone.DANGER, null)).toList()));

        return new AssistantToolResult(data, blocks, List.of(
                AssistantAction.navigate("Ver historial de ventas", AssistantActionTarget.SALES_HISTORY)));
    }

    private static String reason(SaleHistoryResponse change) {
        return change.reason() == null || change.reason().isBlank() ? "Sin motivo registrado" : change.reason();
    }
}
