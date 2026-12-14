Public Class Consultas
    Public Function Usuario(ByVal sUsuario As String, ByVal sNombre As String) As String
        Dim sql As String = "SELECT * FROM Usuarios" & vbCrLf
        sql &= " WHERE Codigo = '" & sUsuario & "'" & vbCrLf
        sql &= " AND Nombre = " & Comillas(sNombre) & vbCrLf
        Return sql
    End Function

    ' Pone comillas pero no las escapa: no protege
    Public Function Comillas(ByVal s As String) As String
        Return "'" & s & "'"
    End Function
End Class