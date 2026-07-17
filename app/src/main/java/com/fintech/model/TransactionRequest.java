package com.fintech.model;

import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

import java.math.BigDecimal;

@Data
@Schema(description = "Payload para criação de uma transação")
public class TransactionRequest {

    @NotBlank(message = "Description is required")
    @Schema(description = "Descrição legível da transação", example = "Depósito de salário", requiredMode = Schema.RequiredMode.REQUIRED)
    private String description;

    @NotNull(message = "Amount is required")
    @DecimalMin(value = "0.01", message = "Amount must be greater than zero")
    @Schema(description = "Valor em BRL (deve ser maior que zero)", example = "5000.00", requiredMode = Schema.RequiredMode.REQUIRED)
    private BigDecimal amount;

    @NotNull(message = "Transaction type is required")
    @Schema(description = "Tipo: CREDIT ou DEBIT", example = "CREDIT", requiredMode = Schema.RequiredMode.REQUIRED)
    private Transaction.TransactionType type;

    @Schema(description = "Referência externa opcional (ex: chave Pix, ID pedido)", example = "pix-uuid-9999", nullable = true)
    private String referenceId;
}
