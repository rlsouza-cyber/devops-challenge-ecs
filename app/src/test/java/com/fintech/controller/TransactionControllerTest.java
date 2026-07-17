package com.fintech.controller;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fintech.exception.TransactionNotFoundException;
import com.fintech.model.Transaction;
import com.fintech.model.TransactionRequest;
import com.fintech.service.TransactionService;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@WebMvcTest(TransactionController.class)
class TransactionControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @MockBean
    private TransactionService service;

    // ── Happy Path ───────────────────────────────────────────────────────────

    @Test
    @DisplayName("POST /api/v1/transactions - should return 201 with created transaction")
    void createTransaction_returns201() throws Exception {
        var request = buildRequest("Salary", new BigDecimal("5000.00"), Transaction.TransactionType.CREDIT);
        var response = buildTransaction("Salary", new BigDecimal("5000.00"), Transaction.TransactionType.CREDIT);

        when(service.create(any())).thenReturn(response);

        mockMvc.perform(post("/api/v1/transactions")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(request)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").isNotEmpty())
                .andExpect(jsonPath("$.status").value("COMPLETED"))
                .andExpect(jsonPath("$.amount").value(5000.00));
    }

    @Test
    @DisplayName("GET /api/v1/transactions/{id} - should return 200 with transaction")
    void findById_returns200() throws Exception {
        String id = UUID.randomUUID().toString();
        var tx = buildTransaction("Test", BigDecimal.TEN, Transaction.TransactionType.DEBIT);
        tx.setId(id);

        when(service.findById(eq(id))).thenReturn(tx);

        mockMvc.perform(get("/api/v1/transactions/{id}", id))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(id));
    }

    @Test
    @DisplayName("GET /api/v1/transactions - should return 200 with list")
    void findAll_returns200() throws Exception {
        when(service.findAll()).thenReturn(List.of(
                buildTransaction("Tx1", BigDecimal.TEN, Transaction.TransactionType.CREDIT),
                buildTransaction("Tx2", BigDecimal.ONE, Transaction.TransactionType.DEBIT)
        ));

        mockMvc.perform(get("/api/v1/transactions"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2));
    }

    @Test
    @DisplayName("DELETE /api/v1/transactions/{id} - should return 200 with cancelled transaction")
    void cancel_returns200() throws Exception {
        String id = UUID.randomUUID().toString();
        var tx = buildTransaction("Test", BigDecimal.TEN, Transaction.TransactionType.DEBIT);
        tx.setId(id);
        tx.setStatus(Transaction.TransactionStatus.CANCELLED);

        when(service.cancel(eq(id))).thenReturn(tx);

        mockMvc.perform(delete("/api/v1/transactions/{id}", id))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("CANCELLED"));
    }

    // ── Error Scenarios ──────────────────────────────────────────────────────

    @Test
    @DisplayName("GET /api/v1/transactions/{id} - should return 404 for unknown ID")
    void findById_returns404() throws Exception {
        when(service.findById(any())).thenThrow(new TransactionNotFoundException("unknown-id"));

        mockMvc.perform(get("/api/v1/transactions/unknown-id"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("NOT_FOUND"));
    }

    @Test
    @DisplayName("POST /api/v1/transactions - should return 400 when amount is negative")
    void createTransaction_negativeAmount_returns400() throws Exception {
        var request = buildRequest("Bad request", new BigDecimal("-50.00"), Transaction.TransactionType.DEBIT);

        mockMvc.perform(post("/api/v1/transactions")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(request)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
    }

    @Test
    @DisplayName("POST /api/v1/transactions - should return 400 when description is blank")
    void createTransaction_blankDescription_returns400() throws Exception {
        var request = buildRequest("", BigDecimal.TEN, Transaction.TransactionType.CREDIT);

        mockMvc.perform(post("/api/v1/transactions")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(request)))
                .andExpect(status().isBadRequest());
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private TransactionRequest buildRequest(String desc, BigDecimal amount, Transaction.TransactionType type) {
        var req = new TransactionRequest();
        req.setDescription(desc);
        req.setAmount(amount);
        req.setType(type);
        return req;
    }

    private Transaction buildTransaction(String desc, BigDecimal amount, Transaction.TransactionType type) {
        return Transaction.builder()
                .id(UUID.randomUUID().toString())
                .description(desc)
                .amount(amount)
                .type(type)
                .status(Transaction.TransactionStatus.COMPLETED)
                .createdAt(Instant.now())
                .build();
    }
}
