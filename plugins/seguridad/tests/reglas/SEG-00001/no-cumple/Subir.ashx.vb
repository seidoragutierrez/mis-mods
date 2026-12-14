Imports System.IO
Imports System.Web

Public Class Subir
    Implements IHttpHandler

    Sub ProcessRequest(ByVal context As HttpContext) Implements IHttpHandler.ProcessRequest
        Dim carpeta As String = context.Server.MapPath("~/UploadFiles/")
        For i As Integer = 0 To context.Request.Files.Count - 1
            Dim fichero As HttpPostedFile = context.Request.Files(i)
            fichero.SaveAs(Path.Combine(carpeta, fichero.FileName))
        Next
        context.Response.Write("OK")
    End Sub

    ReadOnly Property IsReusable() As Boolean Implements IHttpHandler.IsReusable
        Get
            Return False
        End Get
    End Property
End Class