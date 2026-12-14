package com.pawrise.core.pets.data

import okhttp3.MultipartBody
import retrofit2.Response
import retrofit2.http.Body
import retrofit2.http.GET
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Multipart
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Part
import retrofit2.http.Path
import retrofit2.http.Query

interface PetApi {
    @GET("pets")
    suspend fun listPets(): PetListDto

    @POST("pets")
    suspend fun createPet(@Body body: CreatePetRequest): PetDto

    /** Convention 9 : seuls les champs envoyés changent, `null` efface (d'où un objet JSON construit à la main). */
    @PATCH("pets/{petId}")
    suspend fun updatePet(@Path("petId") petId: String, @Body body: JsonObject): PetDto

    @POST("pets/{petId}/photo")
    suspend fun setSamplePhoto(@Path("petId") petId: String, @Body body: SamplePhotoRequest): PetDto

    @Multipart
    @POST("pets/{petId}/photo")
    suspend fun uploadPhoto(@Path("petId") petId: String, @Part file: MultipartBody.Part): PetDto

    @GET("breeds")
    suspend fun listBreeds(@Query("q") query: String?, @Query("limit") limit: Int = 50): BreedListDto

    @PUT("pets/{petId}/collar")
    suspend fun setCollar(@Path("petId") petId: String, @Body body: SetCollarRequest): CollarDto

    /** Route de dev d'API-CORE (hors contrat) : scénario des données de santé simulées du chien. */
    @PUT("dev/pets/{petId}/scenario")
    suspend fun setScenario(@Path("petId") petId: String, @Body body: ScenarioRequest): Response<Unit>
}
