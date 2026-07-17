package com.fintech.controller;

import com.fintech.exception.GlobalExceptionHandler.ErrorResponse;
import com.fintech.model.Transaction;
import com.fintech.model.TransactionRequest;
import com.fintech.service.TransactionService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.media.ArraySchema;
import io.swagger.v3.oas.annotations.media.Content;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.responses.ApiResponses;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Collection;

@RestController
@RequestMapping("/api/v1/transactions")
@RequiredArgsConstructor
@Tag(name = "Transactions", description = "Gerenciamento de transações financeiras (CREDIT / DEBIT)")
public class TransactionController {

    private final TransactionService service;

    @Operation(summary = "Criar transação", description = "Cria uma nova transação financeira do tipo CREDIT ou DEBIT.")
    @ApiResponses({
        @ApiResponse(responseCode = "201", description = "Transação criada com sucesso",
            content = @Content(schema = @Schema(implementation = Transaction.class))),
        @ApiResponse(responseCode = "400", description = "Dados inválidos (amount negativo, description em branco, type ausente)",
            content = @Content(schema = @Schema(implementation = ErrorResponse.class)))
    })
    @PostMapping(consumes = MediaType.APPLICATION_JSON_VALUE, produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Transaction> create(@Valid @RequestBody TransactionRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(service.create(request));
    }

    @Operation(summary = "Buscar por ID", description = "Retorna uma transação pelo seu identificador único (UUID).")
    @ApiResponses({
        @ApiResponse(responseCode = "200", description = "Transação encontrada",
            content = @Content(schema = @Schema(implementation = Transaction.class))),
        @ApiResponse(responseCode = "404", description = "Transação não encontrada",
            content = @Content(schema = @Schema(implementation = ErrorResponse.class)))
    })
    @GetMapping(value = "/{id}", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Transaction> findById(
            @Parameter(description = "UUID da transação", example = "550e8400-e29b-41d4-a716-446655440000")
            @PathVariable String id) {
        return ResponseEntity.ok(service.findById(id));
    }

    @Operation(summary = "Listar todas", description = "Retorna todas as transações registradas.")
    @ApiResponse(responseCode = "200", description = "Lista de transações (pode ser vazia)",
        content = @Content(array = @ArraySchema(schema = @Schema(implementation = Transaction.class))))
    @GetMapping(produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Collection<Transaction>> findAll() {
        return ResponseEntity.ok(service.findAll());
    }

    @Operation(summary = "Cancelar transação", description = "Cancela uma transação existente. Não é possível cancelar transações já CANCELLED ou FAILED.")
    @ApiResponses({
        @ApiResponse(responseCode = "200", description = "Transação cancelada com sucesso",
            content = @Content(schema = @Schema(implementation = Transaction.class))),
        @ApiResponse(responseCode = "404", description = "Transação não encontrada",
            content = @Content(schema = @Schema(implementation = ErrorResponse.class))),
        @ApiResponse(responseCode = "422", description = "Transação já cancelada ou em estado inválido",
            content = @Content(schema = @Schema(implementation = ErrorResponse.class)))
    })
    @DeleteMapping(value = "/{id}", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Transaction> cancel(
            @Parameter(description = "UUID da transação", example = "550e8400-e29b-41d4-a716-446655440000")
            @PathVariable String id) {
        return ResponseEntity.ok(service.cancel(id));
    }
}
